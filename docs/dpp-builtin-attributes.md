# D++ 内置属性标识符

D++ 在 `@属性`、`[[属性]]` 以及裸属性前缀三种写法下识别以下标识符，并转换为
内部 UDA 标记供前端语义和 LLVM 代码生成使用。

| 标识符 | 作用 | 实现 / 限制 |
|---|---|---|
| `_Dlangplus_Inline_` | 强制内联函数 | 设置 `alwaysinline` 与 D 前端 `PINLINE::always` |
| `_Dlangplus_unInline_` | 禁止内联函数 | 设置 `noinline` 与 `PINLINE::never` |
| `_Dlangplus_Pure_` | 无条件按纯函数优化 | LLVM `memory(read)`（类似 `[[gnu::pure]]`） |
| `_Dlangplus_Const_` | 无条件按常量函数优化 | LLVM `memory(none)`（类似 `[[gnu::const]]`）；Debug 下用 D 纯度检查验证函数体，不修改函数名修饰 |
| `_Dlangplus_noDiscard_` / `[[nodiscard]]` | 忽略返回值时告警 | 类似 C++20 `nodiscard`；可用 `cast(void)` 显式忽略，需开启 `-wi` 显示警告 |
| `_Dlangplus_unnull_` | 指针永不为空 | 指针参数加 LLVM `nonnull`；局部指针初始化后生成 `llvm.assume(ptr != null)`；全局变量仅校验类型 |
| `_Dlangplus_RestrictPoint_` | 指针不存在别名 | 指针参数加 LLVM `noalias`，切片参数使用 `separate_storage`；局部/全局变量保留给后续优化 |
| `_Dlangplus_Used_` | 强制保留符号 | 加入 `llvm.used`（函数、全局变量） |
| `_Dlangplus_PackedStruct_` | 紧凑结构体（无填充） | 结构体及成员按 `pack(1)` 布局，等价于逐成员 `align(1)` 的紧凑布局 |
| `_Dlangplus_noAlias_` | 返回值不别名输入指针 | 指针返回值加 LLVM `noalias` 返回属性 |
| `_Global_` | 函数内声明视为全局变量赋值 | 函数内 `_Global_ x = expr;` 转换为对同名外层变量的赋值；`_Global_ x;` 声明无操作 |
| `__llvmattribute__("key"[, "value"])` | 直接传递 LLVM 属性 | 例如 `__llvmattribute__("nounwind")`；支持函数/参数属性 |

D 语言已有等价语义的属性（如 `pragma(inline, ...)`、`pure` 等）在对应场景下与上述
标识符保持一致的优化效果；LLVM 无法直接表达的全局变量 `nonnull` / `restrict`
只做类型校验而不伪造属性。
