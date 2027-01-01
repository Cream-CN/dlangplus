#include "gen/uda.h"

#include "dmd/aggregate.h"
#include "dmd/attrib.h"
#include "dmd/declaration.h"
#include "dmd/errors.h"
#include "dmd/expression.h"
#include "dmd/id.h"
#include "dmd/identifier.h"
#include "dmd/module.h"
#include "driver/cl_options_sanitizers.h"
#include "gen/irstate.h"
#include "gen/llvm.h"
#include "gen/llvmhelpers.h"
#include "ir/irfunction.h"
#include "ir/irvar.h"
#include "llvm/ADT/StringExtras.h"
#include "llvm/IR/Attributes.h"
#include "llvm/Support/MathExtras.h"
#include "llvm/ADT/StringSwitch.h"
#include <cstddef>
#include <cstdio>

using namespace dmd;


namespace {

/// Checks whether `moduleDecl` is in the ldc package and it's identifier is
/// `id`.
bool isMagicModule(const ModuleDeclaration *moduleDecl, const Identifier *id) {
  if (!moduleDecl)
    return false;

  if (moduleDecl->id != id) {
    return false;
  }

  if (moduleDecl->packages.length != 1 ||
      moduleDecl->packages.ptr[0] != Id::ldc) {
    return false;
  }
  return true;
}

/// Checks whether the type of `e` is a struct from an ldc recognised module,
/// i.e. ldc.attributes or ldc.dcompute.
bool isFromMagicModule(const StructLiteralExp *e, const Identifier *id) {
  auto moduleDecl = e->sd->getModule()->md;
  return isMagicModule(moduleDecl, id);
}

StructLiteralExp *getLdcAttributesStruct(Expression *attr) {
  // See whether we can evaluate the attribute at compile-time. All the LDC
  // attributes are struct literals that may be constructed using a CTFE
  // function.
  unsigned prevErrors = global.startGagging();
  auto e = ctfeInterpret(attr);
  if (global.endGagging(prevErrors)) {
    return nullptr;
  }

  if (auto sle = e->isStructLiteralExp()) {
    if (isFromMagicModule(sle, Id::attributes))
      return sle;
  }

  return nullptr;
}

void checkStructElems(StructLiteralExp *sle, ArrayParam<Type *> elemTypes) {
  if (sle->elements->length != elemTypes.size()) {
    error(sle->loc,
          "unexpected field count in `%s`; does druntime not match compiler "
          "version?",
          sle->sd->toPrettyChars());
    fatal();
  }

  for (size_t i = 0; i < sle->elements->length; ++i) {
    if ((*sle->elements)[i]->type->toBasetype() != elemTypes[i]) {
      error(sle->loc,
            "invalid field type in `%s`; does druntime not match compiler "
            "version?",
            sle->sd->toPrettyChars());
      fatal();
    }
  }
}

struct DppAttr {
  Loc loc;
  std::string rawName;
  std::string kind;
  std::string arg1;
  std::string arg2;
};

/// Decode a runtime-nonce, length-prefixed D++ builtin attribute marker.
bool decodeDppAttr(Expression *attr, DppAttr &out) {
  auto se = attr->isStringExp();
  if (!se || se->sz != 1 || !se->string)
    return false;
  static constexpr llvm::StringLiteral kPrefix("__dlangplus_attr_v2__:");
  llvm::StringRef value(static_cast<const char *>(se->string), se->len);
  if (!value.consume_front(kPrefix))
    return false;

  auto readField = [&value](llvm::StringRef &field) -> bool {
    size_t n = 0;
    size_t digits = 0;
    while (!value.empty() && value.front() >= '0' && value.front() <= '9') {
      if (digits >= 18)
        return false;
      n = n * 10 + static_cast<size_t>(value.front() - '0');
      value = value.drop_front();
      ++digits;
    }
    if (digits == 0 || value.empty() || value.front() != ':')
      return false;
    value = value.drop_front();
    if (n > value.size())
      return false;
    field = value.substr(0, n);
    value = value.drop_front(n);
    return true;
  };

  llvm::StringRef raw, kind, arg1, arg2;
  if (!readField(raw) || !readField(kind) || !readField(arg1) ||
      !readField(arg2) || !value.empty())
    return false;
  out.loc = attr->loc;
  out.rawName = raw.str();
  out.kind = kind.str();
  out.arg1 = arg1.str();
  out.arg2 = arg2.str();
  return true;
}

bool dppParseUnsigned(llvm::StringRef text, uint64_t &out) {
  if (text.empty())
    return false;
  uint64_t value = 0;
  for (char c : text) {
    if (c < '0' || c > '9')
      return false;
    const uint64_t digit = static_cast<uint64_t>(c - '0');
    if (value > (UINT64_MAX - digit) / 10)
      return false;
    value = value * 10 + digit;
  }
  out = value;
  return true;
}

bool dppIsAllowedStringAttr(llvm::StringRef key) {
  return key == "target-cpu" || key == "target-features" ||
         key == "tune-cpu" || key == "frame-pointer" ||
         key == "stack-protector" || key == "stack-protector-buffer-size" ||
         key == "no-jump-tables" || key == "patchable-function" ||
         key == "function-return" || key == "warn-stack-size" ||
         key == "instrument-function-entry" ||
         key == "instrument-function-exit" || key == "probe-stack" ||
         key == "stack-probe-size" || key == "disable-tail-calls" ||
         key == "split-stack" || key == "implicit-section-name";
}

bool dppParseMemoryEffects(llvm::StringRef value,
                           llvm::MemoryEffects &effects) {
  if (value == "none") {
    effects = llvm::MemoryEffects::none();
    return true;
  }
  if (value == "read") {
    effects = llvm::MemoryEffects::readOnly();
    return true;
  }
  if (value == "write") {
    effects = llvm::MemoryEffects::writeOnly();
    return true;
  }
  if (value == "readwrite" || value == "unknown" || value == "modref") {
    effects = llvm::MemoryEffects::unknown();
    return true;
  }
  return false;
}

void applyLLVMAttrValue(llvm::StringRef key, llvm::StringRef value,
                        llvm::AttrBuilder &attrs) {
  if (value.empty()) {
    const auto kind = llvm::Attribute::getAttrKindFromName(key);
    if (kind != llvm::Attribute::None) {
      attrs.addAttribute(kind);
    } else {
      attrs.addAttribute(key);
    }
  } else {
    attrs.addAttribute(key, value);
  }
}

bool applyDppLLVMAttrValue(llvm::StringRef key, llvm::StringRef value,
                           llvm::AttrBuilder &attrs, bool isParam, Loc loc) {
  if (key.empty()) {
    error(loc, "`__llvmattribute__` requires a non-empty attribute name");
    return false;
  }
  if (key == "memory") {
    llvm::MemoryEffects effects = llvm::MemoryEffects::none();
    if (!dppParseMemoryEffects(value, effects)) {
      error(loc,
            "`__llvmattribute__`: invalid `memory` value `%.*s`; expected "
            "one of none, read, write, readwrite",
            static_cast<int>(value.size()), value.data());
      return false;
    }
    if (isParam) {
      error(loc, "`__llvmattribute__`: `memory` is not a valid parameter attribute");
      return false;
    }
    attrs.addMemoryAttr(effects);
    return true;
  }

  const auto kind = llvm::Attribute::getAttrKindFromName(key);
  if (kind == llvm::Attribute::None) {
    if (dppIsAllowedStringAttr(key)) {
      if (value.empty()) {
        error(loc, "`__llvmattribute__`: string attribute `%.*s` requires a value",
              static_cast<int>(key.size()), key.data());
        return false;
      }
      if (isParam) {
        error(loc, "`__llvmattribute__`: string attribute `%.*s` is only valid on functions",
              static_cast<int>(key.size()), key.data());
        return false;
      }
      attrs.addAttribute(key, value);
      return true;
    }
    error(loc, "`__llvmattribute__`: unknown LLVM attribute `%.*s`",
          static_cast<int>(key.size()), key.data());
    return false;
  }

  if (isParam) {
    if (!llvm::Attribute::canUseAsParamAttr(kind)) {
      error(loc, "`__llvmattribute__`: `%.*s` is not valid on parameters",
            static_cast<int>(key.size()), key.data());
      return false;
    }
  } else if (!llvm::Attribute::canUseAsFnAttr(kind)) {
    error(loc, "`__llvmattribute__`: `%.*s` is not valid on functions",
          static_cast<int>(key.size()), key.data());
    return false;
  }
  if (llvm::Attribute::isTypeAttrKind(kind)) {
    error(loc,
          "`__llvmattribute__`: type attribute `%.*s` is not supported by the string interface",
          static_cast<int>(key.size()), key.data());
    return false;
  }

  switch (kind) {
  case llvm::Attribute::Alignment: {
    uint64_t n = 0;
    if (!dppParseUnsigned(value, n) || n == 0 || !llvm::isPowerOf2_64(n)) {
      error(loc, "`__llvmattribute__`: `align` requires a positive power-of-two integer");
      return false;
    }
    attrs.addAlignmentAttr(llvm::Align(n));
    return true;
  }
  case llvm::Attribute::StackAlignment: {
    uint64_t n = 0;
    if (!dppParseUnsigned(value, n) || n == 0 || !llvm::isPowerOf2_64(n)) {
      error(loc, "`__llvmattribute__`: `alignstack` requires a positive power-of-two integer");
      return false;
    }
    attrs.addStackAlignmentAttr(llvm::Align(n));
    return true;
  }
  case llvm::Attribute::Dereferenceable:
  case llvm::Attribute::DereferenceableOrNull: {
    uint64_t n = 0;
    if (!dppParseUnsigned(value, n)) {
      error(loc, "`__llvmattribute__`: `%.*s` requires a non-negative integer",
            static_cast<int>(key.size()), key.data());
      return false;
    }
    if (kind == llvm::Attribute::Dereferenceable)
      attrs.addDereferenceableAttr(n);
    else
      attrs.addDereferenceableOrNullAttr(n);
    return true;
  }
  case llvm::Attribute::AllocSize:
  case llvm::Attribute::VScaleRange: {
    error(loc, "`__llvmattribute__`: integer attribute `%.*s` is not supported yet",
          static_cast<int>(key.size()), key.data());
    return false;
  }
  default:
    break;
  }

  if (!value.empty()) {
    error(loc, "`__llvmattribute__`: attribute `%.*s` does not accept a value",
          static_cast<int>(key.size()), key.data());
    return false;
  }
  attrs.addAttribute(kind);
  return true;
}

/// Returns the StructLiteralExp magic attribute with identifier `id` from
/// the ldc magic module with identifier `module_id` (attributes or dcompute)
/// if it is applied to `sym`, otherwise returns nullptr.
StructLiteralExp *getMagicAttribute(Dsymbol *sym, const Identifier *id,
                                    const Identifier *module_id) {
  if (!sym->userAttribDecl())
    return nullptr;
  
  Expressions *attrs = getAttributes(sym->userAttribDecl());
  expandTuples(attrs);

  if (!attrs)
    return nullptr;
  for (auto exp : *attrs) {
    unsigned prevErrors = global.startGagging();
    auto e = ctfeInterpret(exp);
    if (global.endGagging(prevErrors))
      continue;

    if (e->op == EXP::structLiteral) {
      auto sle = e->isStructLiteralExp();
      
      if (sle->sd->ident == id && isFromMagicModule(sle, module_id)) {
        return sle;
      }
    }
  }
  return nullptr;
}

/// Returns the _last_ StructLiteralExp magic attribute with identifier `id`
/// from the ldc magic module with identifier `from` (attributes or dcompute) if
/// it is applied to `sym`, otherwise returns nullptr.
StructLiteralExp *getLastMagicAttribute(Dsymbol *sym, const Identifier *id,
                                        const Identifier *from) {
  if (!sym->userAttribDecl())
    return nullptr;

  // Loop over all UDAs and find the last match
  StructLiteralExp *lastMatch = nullptr;
  Expressions *attrs = getAttributes(sym->userAttribDecl());
  expandTuples(attrs);
  for (auto attr : *attrs) {
    if (auto sle = attr->isStructLiteralExp())
      if (isFromMagicModule(sle, from) && id == sle->sd->ident)
        lastMatch = sle;
  }

  return lastMatch;
}

/// Calls `action` for each magic attribute with identifier `id` from
/// the ldc magic module with identifier `from` (attributes or dcompute)
/// applied to `sym`.
void callForEachMagicAttribute(Dsymbol &sym, const Identifier *id,
                               const Identifier *from,
                               std::function<void(StructLiteralExp *)> action) {
  if (!sym.userAttribDecl())
    return;

  // Loop over all UDAs and call `action` if a match was found.
  Expressions *attrs = getAttributes(sym.userAttribDecl());
  expandTuples(attrs);
  for (auto attr : *attrs) {
    if (auto sle = attr->isStructLiteralExp())
      if (isFromMagicModule(sle, from) && id == sle->sd->ident)
        action(sle);
  }
}

sinteger_t getIntElem(StructLiteralExp *sle, size_t idx) {
  auto arg = (*sle->elements)[idx];
  return toInteger(arg);
}

llvm::StringRef getStringElem(StructLiteralExp *sle, size_t idx) {
  if (auto arg = (*sle->elements)[idx]) {
    if (auto strexp = arg->isStringExp()) {
      DString str = strexp->peekString();
      return {str.ptr, str.length};
    }
  }
  // Default initialized element (arg->op == TOKnull)
  return {};
}

llvm::StringRef getFirstElemString(StructLiteralExp *sle) {
  return getStringElem(sle, 0);
}

// @allocSize(1)
// @allocSize(0,2)
void applyAttrAllocSize(StructLiteralExp *sle, IrFunction *irFunc) {
  checkStructElems(sle, {Type::tint32, Type::tint32});
  auto sizeArgIdx = getIntElem(sle, 0);
  auto numArgIdx = getIntElem(sle, 1);

  // Get the number of parameters that the user specified (excluding the
  // implicit `this` parameter)
  auto numUserParams = irFunc->irFty.args.size();

  // Verify that the index values are valid
  bool hasErrors = false;
  if (sizeArgIdx + 1 > sinteger_t(numUserParams)) {
    error(sle->loc,
          "`@ldc.attributes.allocSize.sizeArgIdx=%d` too large for "
          "function `%s` with %d arguments.",
          (int)sizeArgIdx, irFunc->decl->toChars(), (int)numUserParams);
    hasErrors = true;
  }
  if (numArgIdx + 1 > sinteger_t(numUserParams)) {
    error(sle->loc,
          "`@ldc.attributes.allocSize.numArgIdx=%d` too large for "
          "function `%s` with %d arguments.",
          (int)numArgIdx, irFunc->decl->toChars(), (int)numUserParams);
    hasErrors = true;
  }
  if (hasErrors)
    return;

  // Get the number of parameters of the function in LLVM IR. This includes
  // the `this` and sret parameters.
  const auto llvmNumParams = irFunc->irFty.funcType->getNumParams();

  // Offset to correct indices for sret and this parameters.
  // These parameters can never be used for allocsize, and the user-specified
  // index does not account for these.
  unsigned offset = llvmNumParams - numUserParams;

  // Calculate the param indices for the function as defined in LLVM IR
  const auto llvmSizeIdx = sizeArgIdx + offset;
  const auto llvmNumIdx = numArgIdx + offset;

  llvm::AttrBuilder builder(getGlobalContext());
  if (numArgIdx >= 0) {
    builder.addAllocSizeAttr(llvmSizeIdx, llvmNumIdx);
  } else {
    builder.addAllocSizeAttr(llvmSizeIdx, std::optional<unsigned>());
  }

  llvm::Function *func = irFunc->getLLVMFunc();

  func->addFnAttrs(builder);
}

// @llvmAttr("key", "value")
// @llvmAttr("key")
void applyAttrLLVMAttr(StructLiteralExp *sle, llvm::AttrBuilder &attrs) {
  checkStructElems(sle, {Type::tstring, Type::tstring});
  llvm::StringRef key = getStringElem(sle, 0);
  llvm::StringRef value = getStringElem(sle, 1);
  applyLLVMAttrValue(key, value, attrs);
}

// @llvmFastMathFlag("flag")
void applyAttrLLVMFastMathFlag(StructLiteralExp *sle, IrFunction *irFunc) {
  checkStructElems(sle, {Type::tstring});
  llvm::StringRef value = getStringElem(sle, 0);

  if (value == "clear") {
    irFunc->FMF.clear();
  } else if (value == "fast") {
    irFunc->FMF.setFast();
  } else if (value == "contract") {
    irFunc->FMF.setAllowContract(true);
  } else if (value == "nnan") {
    irFunc->FMF.setNoNaNs();
  } else if (value == "ninf") {
    irFunc->FMF.setNoInfs();
  } else if (value == "nsz") {
    irFunc->FMF.setNoSignedZeros();
  } else if (value == "arcp") {
    irFunc->FMF.setAllowReciprocal();
  } else {
    warning(sle->loc,
        "ignoring unrecognized flag parameter `%.*s` for `@ldc.attributes.%s`",
        static_cast<int>(value.size()), value.data(),
        sle->sd->ident->toChars());
  }
}

void applyAttrOptStrategy(StructLiteralExp *sle, IrFunction *irFunc) {
  checkStructElems(sle, {Type::tstring});
  llvm::StringRef value = getStringElem(sle, 0);

  llvm::Function *func = irFunc->getLLVMFunc();
  if (value == "none") {
    if (irFunc->decl->inlining == PINLINE::always) {
      error(sle->loc,
            "cannot combine `@ldc.attributes.%s(\"none\")` with "
            "`pragma(inline, true)`",
            sle->sd->ident->toChars());
      return;
    }
    irFunc->decl->inlining = PINLINE::never;
    func->addFnAttr(llvm::Attribute::OptimizeNone);
  } else if (value == "optsize") {
    func->addFnAttr(llvm::Attribute::OptimizeForSize);
  } else if (value == "minsize") {
    func->addFnAttr(llvm::Attribute::MinSize);
  } else {
    warning(sle->loc,
        "ignoring unrecognized parameter `%.*s` for `@ldc.attributes.%s`",
        static_cast<int>(value.size()), value.data(),
        sle->sd->ident->toChars());
  }
}

void applyAttrSection(StructLiteralExp *sle, llvm::GlobalObject *globj) {
  checkStructElems(sle, {Type::tstring});
  globj->setSection(getFirstElemString(sle));
}

void applyAttrTarget(StructLiteralExp *sle, llvm::Function *func,
                     IrFunction *irFunc) {
  // TODO: this is a rudimentary implementation for @target. Many more
  // target-related attributes could be applied to functions (not just for
  // @target): clang applies many attributes that LDC does not.
  // The current implementation here does not do any checking of the specified
  // string and simply passes all to llvm.

  checkStructElems(sle, {Type::tstring});
  llvm::StringRef targetspec = getFirstElemString(sle);

  if (targetspec.empty() || targetspec == "default")
    return;

  llvm::StringRef CPU;
  std::vector<std::string> features;

  // Preserve the order of the features as they appear in the source
  // code. `hasFnAttribute` returns all the features accumulated
  // so far and they should remain at the beginning of the result.
  if (func->hasFnAttribute("target-features")) {
    auto attr = func->getFnAttribute("target-features");
    features.push_back(std::string(attr.getValueAsString()));
  }

  llvm::SmallVector<llvm::StringRef, 4> fragments;
  llvm::SplitString(targetspec, fragments, ",");
  // special strings: "arch=<cpu>", "tune=<...>", "fpmath=<...>"
  // if string starts with "no-", strip "no"
  // otherwise add "+"
  for (auto s : fragments) {
    s = s.trim();
    if (s.empty())
      continue;

    if (s.starts_with("arch=")) {
      // TODO: be smarter than overwriting the previous arch= setting
      CPU = s.drop_front(5);
      continue;
    }
    if (s.starts_with("tune=")) {
      // clang 3.8 ignores tune= too
      continue;
    }
    if (s.starts_with("fpmath=")) {
      // TODO: implementation; clang 3.8 ignores fpmath= too
      continue;
    }
    if (s.starts_with("no-")) {
      std::string f = (std::string("-") + s.drop_front(3)).str();
      features.emplace_back(std::move(f));
      continue;
    }
    std::string f = (std::string("+") + s).str();
    features.emplace_back(std::move(f));
  }

  if (!CPU.empty()) {
    func->addFnAttr("target-cpu", CPU);
    irFunc->targetCpuOverridden = true;
  }

  if (!features.empty()) {
    func->addFnAttr("target-features",
                    llvm::join(features.begin(), features.end(), ","));
    irFunc->targetFeaturesOverridden = true;
  }
}

void applyAttrAssumeUsed(IRState &irs, StructLiteralExp *sle,
                         llvm::Constant *symbol) {
  checkStructElems(sle, {});
  irs.usedArray.push_back(symbol);
}

/// Tries to recognize the calling convention,
/// TODO: Add support "cc <n>"
/// Returns true if succesful, with the calling convention in 'callconv'.
/// Returns false if unsuccesful.
bool parseCallingConvention(llvm::StringRef name,
                            llvm::CallingConv::ID *callconv) {

  llvm::CallingConv::ID conv_id =
      llvm::StringSwitch<llvm::CallingConv::ID>(name)
          // Names recognized by Clang (see Clang's
          // CodeGenTypes::ClangCallConvToLLVMCallConv):
          .Case("stdcall", llvm::CallingConv::X86_StdCall)
          .Case("fastcall", llvm::CallingConv::X86_FastCall)
          .Case("regcall", llvm::CallingConv::X86_RegCall)
          .Case("thiscall", llvm::CallingConv::X86_ThisCall)
          .Case("ms_abi", llvm::CallingConv::Win64)
          .Case("sysv_abi", llvm::CallingConv::X86_64_SysV)
          .Case("pcs(\"aapcs\")", llvm::CallingConv::ARM_AAPCS)
          .Case("pcs(\"aapcs-vfp\")", llvm::CallingConv::ARM_AAPCS_VFP)
          .Case("intel_ocl_bicc", llvm::CallingConv::Intel_OCL_BI)
          .Case("pascal",
                llvm::CallingConv::C) // Check Clang, this may change in future
          .Case("vectorcall", llvm::CallingConv::X86_VectorCall)
          .Case("aarch64_vector_pcs", llvm::CallingConv::AArch64_VectorCall)
          .Case("preserve_most", llvm::CallingConv::PreserveMost)
          .Case("preserve_all", llvm::CallingConv::PreserveAll)
          .Case("swiftcall", llvm::CallingConv::Swift)
          .Case("swiftasynccall", llvm::CallingConv::SwiftTail)

          // Names recognized in LLVM IR (see LLVM's
          // LLParser::parseOptionalCallingConv):
          .Case("ccc", llvm::CallingConv::C)
          .Case("fastcc", llvm::CallingConv::Fast)
          .Case("coldcc", llvm::CallingConv::Cold)
          .Case("cfguard_checkcc", llvm::CallingConv::CFGuard_Check)
          .Case("x86_stdcallcc", llvm::CallingConv::X86_StdCall)
          .Case("x86_fastcallcc", llvm::CallingConv::X86_FastCall)
          .Case("x86_regcallcc", llvm::CallingConv::X86_RegCall)
          .Case("x86_thiscallcc", llvm::CallingConv::X86_ThisCall)
          .Case("x86_vectorcallcc", llvm::CallingConv::X86_VectorCall)
          .Case("arm_apcscc", llvm::CallingConv::ARM_APCS)
          .Case("arm_aapcscc", llvm::CallingConv::ARM_AAPCS)
          .Case("arm_aapcs_vfpcc", llvm::CallingConv::ARM_AAPCS_VFP)
          .Case("aarch64_vector_pcs", llvm::CallingConv::AArch64_VectorCall)
          .Case("aarch64_sve_vector_pcs",
                llvm::CallingConv::AArch64_SVE_VectorCall)
          .Case("msp430_intrcc", llvm::CallingConv::MSP430_INTR)
          .Case("avr_intrcc", llvm::CallingConv::AVR_INTR)
          .Case("avr_signalcc", llvm::CallingConv::AVR_SIGNAL)
          .Case("ptx_kernel", llvm::CallingConv::PTX_Kernel)
          .Case("ptx_device", llvm::CallingConv::PTX_Device)
          .Case("spir_kernel", llvm::CallingConv::SPIR_KERNEL)
          .Case("spir_func", llvm::CallingConv::SPIR_FUNC)
          .Case("intel_ocl_bicc", llvm::CallingConv::Intel_OCL_BI)
          .Case("x86_64_sysvcc", llvm::CallingConv::X86_64_SysV)
          .Case("win64cc", llvm::CallingConv::Win64)
          .Case("webkit_jscc", llvm::CallingConv::WASM_EmscriptenInvoke)
          .Case("anyregcc", llvm::CallingConv::AnyReg)
          .Case("preserve_mostcc", llvm::CallingConv::PreserveMost)
          .Case("preserve_allcc", llvm::CallingConv::PreserveAll)
          .Case("ghccc", llvm::CallingConv::GHC)
          .Case("swiftcc", llvm::CallingConv::Swift)
          .Case("swifttailcc", llvm::CallingConv::SwiftTail)
          .Case("x86_intrcc", llvm::CallingConv::X86_INTR)
          .Case("hhvmcc", llvm::CallingConv::DUMMY_HHVM)
          .Case("hhvm_ccc", llvm::CallingConv::DUMMY_HHVM_C)
          .Case("cxx_fast_tlscc", llvm::CallingConv::CXX_FAST_TLS)
          .Case("amdgpu_vs", llvm::CallingConv::AMDGPU_VS)
          .Case("amdgpu_gfx", llvm::CallingConv::AMDGPU_Gfx)
          .Case("amdgpu_ls", llvm::CallingConv::AMDGPU_LS)
          .Case("amdgpu_hs", llvm::CallingConv::AMDGPU_HS)
          .Case("amdgpu_es", llvm::CallingConv::AMDGPU_ES)
          .Case("amdgpu_gs", llvm::CallingConv::AMDGPU_GS)
          .Case("amdgpu_ps", llvm::CallingConv::AMDGPU_PS)
          .Case("amdgpu_cs", llvm::CallingConv::AMDGPU_CS)
          .Case("amdgpu_kernel", llvm::CallingConv::AMDGPU_KERNEL)
          .Case("tailcc", llvm::CallingConv::Tail)

          .Case("default", llvm::CallingConv::MaxID - 1)
          .Default(llvm::CallingConv::MaxID);

  bool success = (conv_id != llvm::CallingConv::MaxID);
  if (success && callconv)
    *callconv = conv_id;
  return success;
}

} // anonymous namespace

bool hasDppBuiltinAttr(Dsymbol *sym, const char *kind) {
  if (!sym || !sym->userAttribDecl())
    return false;
  Expressions *attrs = getAttributes(sym->userAttribDecl());
  if (!attrs)
    return false;
  expandTuples(attrs);
  for (auto &attr : *attrs) {
    DppAttr dpp;
    if (decodeDppAttr(attr, dpp) && dpp.kind == kind)
      return true;
  }
  return false;
}

void applyVarDeclUDAs(VarDeclaration *decl, llvm::GlobalVariable *gvar) {
  if (!decl->userAttribDecl())
    return;

  Expressions *attrs = getAttributes(decl->userAttribDecl());
  expandTuples(attrs);
  for (auto &attr : *attrs) {
    DppAttr dpp;
    if (decodeDppAttr(attr, dpp)) {
      if (dpp.kind == "used") {
        gIR->usedArray.push_back(gvar);
      } else if (dpp.kind == "global") {
        // Module-level `_Global_` variables are already globals.
      } else if (dpp.kind == "nodiscard") {
        // Handled during semantic analysis for functions only.
      } else if (dpp.kind == "nonnull" || dpp.kind == "restrict") {
        // LLVM has no direct nonnull/noalias attributes for global variable
        // storage; parameters and local pointer variables carry the stronger
        // LLVM attributes/assumptions instead.
        if (decl->type->toBasetype()->ty != TY::Tpointer &&
            decl->type->toBasetype()->ty != TY::Tarray) {
          error(dpp.loc, dpp.kind == "nonnull"
                             ? "`_Dlangplus_unnull_` requires a pointer variable"
                             : "`_Dlangplus_RestrictPoint_` requires a pointer variable");
        }
      } else {
        error(dpp.loc, "D++ attribute `%s` is only valid on functions",
              dpp.kind.c_str());
      }
      continue;
    }
    auto sle = getLdcAttributesStruct(attr);
    if (!sle)
      continue;

    auto ident = sle->sd->ident;
    if (ident == Id::udaSection) {
      applyAttrSection(sle, gvar);
    } else if (ident == Id::udaHidden) {
      if (!decl->isExport()) // export visibility is stronger
        gvar->setVisibility(LLGlobalValue::HiddenVisibility);
    } else if (ident == Id::udaOptStrategy || ident == Id::udaTarget) {
      error(sle->loc,
            "special attribute `ldc.attributes.%s` is only valid for functions",
            ident->toChars());
    } else if (ident == Id::udaAssumeUsed) {
      applyAttrAssumeUsed(*gIR, sle, gvar);
    } else if (ident == Id::udaWeak) {
      // @weak is applied elsewhere
    } else if (ident == Id::udaDynamicCompile ||
               ident == Id::udaDynamicCompileEmit ||
               ident == Id::udaCallingConvention) {
      error(sle->loc,
            "special attribute `ldc.attributes.%s` is only valid for functions",
            ident->toChars());
    } else if (ident == Id::udaDynamicCompileConst) {
      getIrGlobal(decl)->dynamicCompileConst = true;
    } else {
      warning(sle->loc,
          "ignoring unrecognized special attribute `ldc.attributes.%s`",
          ident->toChars());
    }
  }
}

void applyLocalVarUDAs(VarDeclaration *decl, llvm::Value *storage) {
  if (!decl || !storage || !decl->userAttribDecl())
    return;
  if (decl->type->toBasetype()->ty != TY::Tpointer)
    return;
  Expressions *attrs = getAttributes(decl->userAttribDecl());
  if (!attrs)
    return;
  expandTuples(attrs);
  for (auto &attr : *attrs) {
    DppAttr dpp;
    if (!decodeDppAttr(attr, dpp))
      continue;
    if (dpp.kind == "nonnull") {
      LLValue *ptr = DtoLoad(getOpaquePtrType(), storage, ".dpp.nonnull");
      auto *nullPtr = llvm::ConstantPointerNull::get(
          llvm::cast<llvm::PointerType>(ptr->getType()));
      auto *cmp = gIR->ir->CreateICmpNE(ptr, nullPtr);
      gIR->ir->CreateCall(GET_INTRINSIC_DECL(assume, {}), {cmp});
    } else if (dpp.kind == "restrict") {
      LLValue *ptr = DtoLoad(getOpaquePtrType(), storage, ".dpp.restrict");
      auto *irFunc = gIR->func();
      auto *assumeFn = GET_INTRINSIC_DECL(assume, {});
      auto *trueVal = llvm::ConstantInt::getTrue(gIR->context());
      for (auto *other : irFunc->dppRestrictPtrs) {
        LLValue *ptrs[] = {ptr, other};
        llvm::OperandBundleDef ob("separate_storage", ptrs);
        gIR->ir->CreateCall(assumeFn, {trueVal}, {ob});
      }
      irFunc->dppRestrictPtrs.push_back(ptr);
    }
  }
}

void applyFuncDeclUDAs(FuncDeclaration *decl, IrFunction *irFunc) {
  // function UDAs
  if (decl->userAttribDecl()) {
    llvm::Function *func = irFunc->getLLVMFunc();
    assert(func);

    Expressions *attrs = getAttributes(decl->userAttribDecl());
    expandTuples(attrs);
    bool dppInline = false;
    bool dppNoInline = false;
    bool dppPure = false;
    bool dppConst = false;
    for (auto &attr : *attrs) {
      DppAttr dpp;
      if (decodeDppAttr(attr, dpp)) {
        if (dpp.kind == "inline") {
          dppInline = true;
        } else if (dpp.kind == "noinline") {
          dppNoInline = true;
        } else if (dpp.kind == "pure") {
          dppPure = true;
        } else if (dpp.kind == "constfn") {
          dppConst = true;
        } else if (dpp.kind == "used") {
          gIR->usedArray.push_back(func);
        } else if (dpp.kind == "noalias_return") {
          if (func->getReturnType()->isPointerTy()) {
            func->addRetAttr(llvm::Attribute::NoAlias);
          } else {
            error(dpp.loc, "`_Dlangplus_noAlias_` requires a pointer return type");
          }
        } else if (dpp.kind == "llvmattr") {
          if (dpp.arg1.empty()) {
            error(dpp.loc, "`__llvmattribute__` requires a non-empty attribute name");
          } else {
            llvm::AttrBuilder llvmAttrs(getGlobalContext());
            if (applyDppLLVMAttrValue(dpp.arg1, dpp.arg2, llvmAttrs, false,
                                      dpp.loc))
              func->addFnAttrs(llvmAttrs);
          }
        } else if (dpp.kind == "nodiscard" || dpp.kind == "global" ||
                   dpp.kind == "packed" || dpp.kind == "nonnull" ||
                   dpp.kind == "restrict") {
          // Handled by the frontend or only meaningful on parameters/variables.
        } else {
          error(dpp.loc, "unknown D++ attribute marker `%s`", dpp.kind.c_str());
        }
        continue;
      }
      auto sle = getLdcAttributesStruct(attr);
      if (!sle)
        continue;

      auto ident = sle->sd->ident;
      if (ident == Id::udaAllocSize) {
        applyAttrAllocSize(sle, irFunc);
      } else if (ident == Id::udaLLVMAttr) {
        llvm::AttrBuilder attrs(getGlobalContext());
        applyAttrLLVMAttr(sle, attrs);
        func->addFnAttrs(attrs);
      } else if (ident == Id::udaHidden) {
        if (!decl->isExport()) // export visibility is stronger
          func->setVisibility(LLGlobalValue::HiddenVisibility);
      } else if (ident == Id::udaLLVMFastMathFlag) {
        applyAttrLLVMFastMathFlag(sle, irFunc);
      } else if (ident == Id::udaOptStrategy) {
        applyAttrOptStrategy(sle, irFunc);
      } else if (ident == Id::udaSection) {
        applyAttrSection(sle, func);
      } else if (ident == Id::udaTarget) {
        applyAttrTarget(sle, func, irFunc);
      } else if (ident == Id::udaAssumeUsed) {
        applyAttrAssumeUsed(*gIR, sle, func);
      } else if (ident == Id::udaWeak || ident == Id::udaKernel ||
                 ident == Id::udaNoSanitize ||
                 ident == Id::udaCallingConvention ||
                 ident == Id::udaNoSplitStack) {
        // These UDAs are applied elsewhere, thus should silently be ignored here.
      } else if (ident == Id::udaDynamicCompile) {
        irFunc->dynamicCompile = true;
      } else if (ident == Id::udaDynamicCompileEmit) {
        irFunc->dynamicCompileEmit = true;
      } else if (ident == Id::udaDynamicCompileConst) {
        error(
            sle->loc,
            "special attribute `ldc.attributes.%s` is only valid for variables",
            ident->toChars());
      } else {
        warning(sle->loc,
            "ignoring unrecognized special attribute `ldc.attributes.%s`",
            ident->toChars());
      }
    }
    if (dppInline && dppNoInline) {
      error(decl->loc, "conflicting `_Dlangplus_Inline_` and `_Dlangplus_unInline_` attributes");
    } else if (dppInline) {
      decl->neverInline = false;
      decl->inlining = PINLINE::always;
    } else if (dppNoInline) {
      decl->inlining = PINLINE::never;
      decl->neverInline = true;
    }
    if (dppConst) {
      func->setDoesNotAccessMemory();
    } else if (dppPure) {
      func->setOnlyReadsMemory();
    }
  }

  // parameter UDAs
  auto parameterList = irFunc->type->parameterList;
  for (auto arg : irFunc->irFty.args) {
    if (arg->parametersIdx >= parameterList.length())
      continue;

    auto param =
        Parameter::getNth(parameterList.parameters, arg->parametersIdx);
    if (!param->userAttribDecl)
      continue;

    Expressions *attrs = getAttributes(param->userAttribDecl);
    expandTuples(attrs);
    for (auto &attr : *attrs) {
      DppAttr dpp;
      if (decodeDppAttr(attr, dpp)) {
        if (dpp.kind == "nonnull") {
          if (arg->ltype->isPointerTy()) {
            arg->attrs.addAttribute(llvm::Attribute::NonNull);
          } else {
            error(dpp.loc, "`_Dlangplus_unnull_` requires a pointer parameter");
          }
        } else if (dpp.kind == "restrict") {
          if (arg->ltype->isPointerTy()) {
            arg->attrs.addAttribute(llvm::Attribute::NoAlias);
          } else if (param->type->toBasetype()->ty == TY::Tarray) {
            arg->isRestrictSlice = true;
          } else {
            error(dpp.loc, "`_Dlangplus_RestrictPoint_` requires a pointer parameter");
          }
        } else if (dpp.kind == "llvmattr") {
          if (dpp.arg1 == "noalias" && !arg->ltype->isPointerTy()) {
            if (param->type->toBasetype()->ty == TY::Tarray)
              arg->isRestrictSlice = true;
          } else {
            applyDppLLVMAttrValue(dpp.arg1, dpp.arg2, arg->attrs, true,
                                  dpp.loc);
          }
        } else if (dpp.kind == "nodiscard" || dpp.kind == "global" ||
                   dpp.kind == "packed" || dpp.kind == "inline" ||
                   dpp.kind == "noinline" || dpp.kind == "pure" ||
                   dpp.kind == "constfn" || dpp.kind == "used" ||
                   dpp.kind == "noalias_return") {
          error(dpp.loc, "D++ attribute `%s` is not valid on parameters",
                dpp.kind.c_str());
        } else {
          error(dpp.loc, "unknown D++ attribute marker `%s`", dpp.kind.c_str());
        }
        continue;
      }
      auto sle = getLdcAttributesStruct(attr);
      if (!sle)
        continue;

      auto ident = sle->sd->ident;
      if (ident == Id::udaLLVMAttr) {
        // noalias is only valid for pointer-type params. For non-pointer
        // types (slices, static arrays, structs, scalars), skip the LLVM
        // attribute. Slice params get separate_storage assumes instead.
        if (getStringElem(sle, 0) == "noalias" &&
            !arg->ltype->isPointerTy()) {
          if (param->type->toBasetype()->ty == TY::Tarray)
            arg->isRestrictSlice = true;
        } else {
          applyAttrLLVMAttr(sle, arg->attrs);
        }
      } else {
        warning(sle->loc,
                "ignoring unrecognized special parameter attribute "
                "`ldc.attributes.%s`",
                ident->toChars());
      }
    }
  }
}

/// Checks whether 'fd' has the @ldc.attributes.callingConvention("...") UDA applied.
/// If so, it returns the calling convention in 'callconv'.
bool hasCallingConventionUDA(FuncDeclaration *fd,
                             llvm::CallingConv::ID *callconv) {
  auto sle =
      getLastMagicAttribute(fd, Id::udaCallingConvention, Id::attributes);
  if (!sle)
    return false;

  checkStructElems(sle, {Type::tstring});
  auto name = getFirstElemString(sle);
  bool success = parseCallingConvention(name, callconv);
  if (!success)
    warning(sle->loc, "ignoring unrecognized calling convention name '%s' for "
                 "`@ldc.attributes.callingConvention`",
                 name.str().c_str());
  return success;
}

/// Checks whether 'sym' has the @ldc.attributes._weak() UDA applied.
bool hasWeakUDA(Dsymbol *sym) {
  auto sle = getMagicAttribute(sym, Id::udaWeak, Id::attributes);
  if (!sle)
    return false;

  checkStructElems(sle, {});
  auto vd = sym->isVarDeclaration();
  if (!(vd && vd->isDataseg()) && !sym->isFuncDeclaration())
    error(sym->loc,
          "`@ldc.attributes.weak` can only be applied to functions or "
          "global variables");
  return true;
}

/// Returns 0 if 'sym' does not have the @ldc.dcompute.compute() UDA applied.
/// Returns 1 + n if 'sym' does and is @compute(n).
extern "C" DComputeCompileFor hasComputeAttr(Dsymbol *sym) {

  auto sle = getMagicAttribute(sym, Id::udaCompute, Id::dcompute);
  if (!sle)
    return DComputeCompileFor::hostOnly;

  checkStructElems(sle, {Type::tint32});

  return static_cast<DComputeCompileFor>(1 + toInteger((*sle->elements)[0]));
}

bool isDeviceArrayComparisonHook(Dsymbol *sym) {
  if (!sym)
    return false;
  Module *m = sym->getModule();
  if (!m)
    return false;
  const ModuleDeclaration *md = m->md;
  if (!md)
    return false;
  // These druntime modules are host-only, but their templates (`__cmp`,
  // `__equals` and helpers like `isEqual`/`at`) are the lowering hooks emitted
  // for array `<`/`==` in device code, so they must not be skipped.
  if (md->packages.length == 3 && md->packages.ptr[0] == Id::core &&
      md->packages.ptr[1] == Id::internal && md->packages.ptr[2] == Id::array &&
      (md->id == Id::comparison || md->id == Id::equality))
    return true;
  // From core.internal.string only `dstrcmp` is a device-legal hook helper (the
  // `char`/string `__cmp` specialization calls it). The rest of that module
  // (e.g. signedToTempString) contains device-illegal code, so don't exempt the
  // whole module.
  if (md->packages.length == 2 && md->packages.ptr[0] == Id::core &&
      md->packages.ptr[1] == Id::internal && md->id == Id::string)
    return sym->ident == Id::dstrcmp;
  return false;
}

/// Returns whether `sym` has the `@ldc.dcompute._kernel()` UDA applied.
StructLiteralExp *getKernelAttr(Dsymbol *sym) {
  auto sle = getMagicAttribute(sym, Id::udaKernel, Id::dcompute);
  if (!sle)
    return nullptr;

  checkStructElems(sle, {dmd::sarrayOf(Type::tsize_t, 3)});

  if (!sym->isFuncDeclaration() &&
      hasComputeAttr(sym->getModule()) != DComputeCompileFor::hostOnly) {
    error(sym->loc, "`@ldc.dcompute.kernel` can only be applied to functions"
                    " in modules marked `@ldc.dcompute.compute`");
  }

  return sle;
}

/// Check whether `fd` has the `@ldc.attributes.noSplitStack` UDA applied.
bool hasNoSplitStackUDA(FuncDeclaration *fd) {
  auto sle = getMagicAttribute(fd, Id::udaNoSplitStack, Id::attributes);
  return sle != nullptr;
}

/// Creates a mask (for &) of @ldc.attributes.noSanitize UDA applied to the
/// function.
/// If a bit is set in the mask, then the sanitizer is enabled.
/// If a bit is not set in the mask, then the sanitizer is explicitly disabled
/// by @noSanitize.
unsigned getMaskFromNoSanitizeUDA(FuncDeclaration &fd) {
  opts::SanitizerBits inverse_mask = opts::NoneSanitizer;

  callForEachMagicAttribute(fd, Id::udaNoSanitize, Id::attributes,
                            [&inverse_mask](StructLiteralExp *sle) {
    checkStructElems(sle, {Type::tstring});
    auto name = getFirstElemString(sle);
    inverse_mask |= opts::parseSanitizerName(name, [&] {
      warning(sle->loc,
          "unrecognized sanitizer name '%s' for `@ldc.attributes.noSanitize`.",
          name.str().c_str());
    });
  });

  return ~inverse_mask;
}
