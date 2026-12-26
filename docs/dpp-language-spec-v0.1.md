# D++ 语言设计规范（草案 v0.1）

> 定位：在 D 语言（CTFE、mixin、模板、范围、契约、C 互操作、`@safe` 体系）的基础上，
> 把**内存模型从"默认 GC"反转成"默认无 GC、`@usegc` 显式开启"**，并补齐 D 长期存在的
> 所有权弱、ABI 不稳、运行时不可裁剪、生态碎片化四类短板。
>
> 本文档是设计规范草案，包含语法形式、规则约束、示例、迁移策略与已知代价。
> 不含 async/协程（按约定排除）。

---

## 目录

1. 设计目标与非目标
2. GC 策略：`@usegc` 反转
3. 分配模型：三种分配、语言级分配器
4. 所有权与借用
5. 安全分层
6. 契约与类型不变量
7. 类、结构体与多态
8. 模板、CTFE、mixin、反射
9. 数据竞争与 `shared`
10. 语法细节收紧
11. 错误处理与异常
12. ABI 与二进制分发
13. 模块系统
14. 包管理与增量编译
15. 运行时模块化与 GC 变体
16. 迁移与兼容策略
17. 设计代价与权衡
18. 里程碑

---

## 1. 设计目标与非目标

### 1.1 目标

| 编号 | 目标 | 说明 |
|---|---|---|
| G1 | 默认不依赖 GC | 未标注的函数/模块编译产物不链接 GC 运行时也可运行 |
| G2 | 内存安全可静态保证 | `@safe` 代码中不允许悬垂引用、不允许未定义行为 |
| G3 | 保留 D 元编程优势 | CTFE、mixin、模板、编译期反射全部保留并打磨 |
| G4 | 二进制可分发 | 提供版本化稳定 ABI，而非 C 之外全不稳定 |
| G5 | 运行时可按需裁剪 | 最小内核不含 GC、异常、反射、IO |
| G6 | 迁移可行 | 旧 D 代码可通过开关与桥接模块渐进迁移 |

### 1.2 非目标

- 不追求与 C++ 完全特性对齐（不引入多继承、不引入 RTTI 强制化）。
- 不追求取代 C 在极微型 MCU 上的地位（只保证"链接最小运行时"后体积可控）。
- 不引入 async/协程语法（本文档不含）。
- 不做 GC 完全删除：GC 作为可选组件长期保留。

### 1.3 与原版 D 的关键差异一览

| 项目 | 原版 D | D++ |
|---|---|---|
| GC 默认 | 开启 | 关闭 |
| 禁止 GC 的注解 | `@nogc` | 取消（默认即无 GC） |
| 允许 GC 的注解 | 隐式 | 显式 `@usegc` |
| GC 分配入口 | `new T` | `gcNew!T`（仅 `@usegc` 内合法） |
| 引用所有权 | 无显式模型 | `own` / `borrow` 修饰 |
| `class` | 默认可 GC | 必须绑定分配策略 |
| ABI | 不稳定 | 版本化稳定 |
| 运行时 | 单体 | 模块化可选 |

---

## 2. GC 策略：`@usegc` 反转

### 2.1 基本规则

**默认上下文 = no-gc 上下文。** 在任何未标注 `@usegc` 的函数、嵌套作用域中，以下操作编译期报错：

- `gcNew!T(...)` 调用；
- 触发 GC 堆分配的隐式操作：数组追加/拼接 `a ~ b`、`arr.length = n` 扩容、动态数组字面量、
  `std.array.array`、`object.new` 家族、GC 版 `to!string` 等；
- 抛出的异常对象若采用 GC 分配（见 §11）；
- 调用任何标注为 `@usegc` 的函数。

**`@usegc` = 显式许可。** 只有标注后，上述操作才合法。

```d++
@usegc
string greet(string name) {
    return "hello, " ~ name;   // 允许 GC 分配
}
```

### 2.2 三种作用域形式

```d++
// (1) 函数级
@usegc void f() { ... }

// (2) 模块级：整个模块默认许可（迁移老代码的主力）
module legacy.foo;
@usegc:
...

// (3) 块级：局部开启，作用域结束后恢复 no-gc
void g() {
    int x = 1;                 // 无 GC
    @usegc {
        auto s = "a" ~ "b";    // 仅此块内允许
    }
}
```

块级 `@usegc` 的生命周期规则：块内创建的 GC 对象在块结束**不会**被强制回收（GC 是全局的），
但块内产生的**引用**不得逃逸出块（编译器检查）。这一点与 §4 借用规则联动。

### 2.3 传播规则

- `@usegc` 不自动向下传播到调用者；调用者必须自己标注，否则报错"调用了可能分配 GC 的函数"。
- 编译器的推断：若函数体内无任何 GC 操作且所有被调函数均非 `@usegc`，可省略标注；
  **但若函数标注 `@usegc` 而其体内实际无 GC 操作，编译器给出 `-warn-redundant-usegc` 提示**（不是错误）。
  目的：避免"到处乱贴 `@usegc`"导致标记失去信息量。

### 2.4 老 D 的 `@nogc` 处理

- `@nogc` 保留为**同义冗余注解**，语义等价于"默认状态"，只为兼容旧源码不报错；
- 编译选项 `-Wdeprecated-nogc` 可对使用 `@nogc` 的代码给出迁移警告（建议改为删除标注）。

---

## 3. 分配模型

### 3.1 三种分配必须语法可区分

原版 D 用同一个 `new` 走 GC，导致"这段代码是否引入 GC"无法从语法判断。D++ 拆开：

| 分配方式 | 语法 | 所有者 | 是否需 `@usegc` |
|---|---|---|---|
| 栈 / scope | `scope T x = ...;`，`scope T[] buf = ...;` | 作用域 | 否 |
| 手动堆 | `allocNew!T(alloc, args...)` / 显式分配器 | 调用者 | 否 |
| GC 堆 | `gcNew!T(args...)` | GC | **是** |

```d++
void demo() {
    scope int[16] buf;                    // 栈，零分配
    auto node = allocNew!Node(myPool);    // 池分配，手动回收
    ...
    destroy(node);                        // 显式销毁 + 归还分配器
}
```

### 3.2 分配器提升到语言层

`std.experimental.allocator` 的问题：纯库方案，类型签名里看不出来，容器偷偷用 GC。
D++：

1. **容器默认分配器泛型**：`Vector!T` 必须携带分配器（`Vector!(int, PoolAlloc)`），
   或使用 `Vector!int` 时由作用域上下文推导；
2. **分配器可编译期校验**：函数可声明所需分配器能力（如"需要 `Alloc` 提供 `reallocate`"），
   不满足则实例化失败并给出可读诊断；
3. **分配器不进入 ABI**（避免分配器实现差异污染符号），只在编译期约束（见 §12）。

```d++
struct Vector(T, A = ScopeAlloc) if (isAllocator!A) { ... }

void use() {
    scope Vector!int v;          // 栈分配器
    Vector!(int, PoolAlloc) v2;  // 池分配器
}
```

### 3.3 "销毁"与"回收"分离

| 操作 | 语义 |
|---|---|
| `destroy(x)` | 调用析构函数 `~this()`，按分配器规则归还内存；GC 对象则等价于"标记可回收" |
| `~this()` | 统一析构时机：scope 出作用域、手动堆在 `destroy`、GC 在回收前（不保证顺序，但保证调用） |

统一规则解决了原版 D "GC 对象析构时机不确定、`scope` 与 GC 混用时析构可能不执行"的经典坑：
**D++ 规定：只要对象的引用在可达性上消失，析构必然发生一次；顺序不保证，但次数与存在性保证。**

---

## 4. 所有权与借用

这是相对原版 D 提升最大、语法代价也最大的一节。

### 4.1 三种引用修饰

| 修饰 | 语义 | 可否转移 | 可否延长生命周期 |
|---|---|---|---|
| `own T` | 独占所有权，唯一持有者 | 可（move） | 是 |
| `borrow T` | 借用，不持有所有权 | 否 | 否 |
| `T`（默认） | 值类型，拷贝语义 | — | — |

```d++
struct Buffer { ... }

own Buffer makeBuf() { ... }              // 返回所有权

void consume(own Buffer b) { ... }        // 接管并销毁

void inspect(borrow Buffer b) { ... }     // 只读借用，调用后不销毁
```

规则：
- `own` 变量在作用域结束时 `destroy`；
- `own` 可 move 给另一个 `own`，原变量进入 moved 状态，再使用是编译错误；
- `borrow` 的生命周期不得超过被借对象的生命周期（由 escape 分析保证）；
- 允许 `borrow` → `own` 的唯一路径是显式 `clone()` 或分配器拷贝，不存在隐式提升。

### 4.2 增强 `scope` 与 escape 检查

保留 D 的 `scope`、`return scope`，但语义更严格：

| 原版 D 问题 | D++ 处理 |
|---|---|
| `scope` 只是"不逃逸"提示，检查保守且常有漏 | 编译期逃逸分析为强制项，`@safe` 下漏判即为 bug |
| 返回值标注 `return scope` 语义模糊 | 拆成 `return own`（返回所有权）、`return borrow`（返回借用，依赖调用者生命周期） |
| 闭包捕获栈变量行为依赖 GC | 捕获默认要求 `own` 或显式 `borrow`，无 GC 编译期拒绝栈变量被长生命周期闭包捕获 |

```d++
borrow int[] view(borrow int[] src) { return src[0..8]; }   // 返回借用，绑定 src 生命周期
```

### 4.3 与 GC 的关系

`@usegc` 出现时，`own`/`borrow` **仍然生效**：GC 对象也需要显式所有权，只是"回收"由 GC 完成，
"析构"仍由所有权规则触发。这避免了原版 D "有 GC 就一切交给 GC、析构顺序乱"的问题。

---

## 5. 安全分层

原版三档（`@safe` / `@trusted` / `@system`）信息量不足。D++ 分四档：

| 层级 | 保证 | 典型用途 |
|---|---|---|
| `@pure-safe` | 无副作用、无分配、无别名风险、可 CTFE | 核心算法、常量计算、哈希 |
| `@safe` | 内存安全（含借用检查、边界检查），允许分配器分配 | 绝大多数业务代码 |
| `@trusted(<不变量说明>)` | 局部信任块，必须写明安全理由 | 与 C 交互、底层容器 |
| `@system` | 不受限，裸指针、`cast`、内联汇编 | 运行时、驱动、极端性能路径 |

规则细节：

1. `@trusted` 必须携带不变量说明（字符串），编译器把说明写入元数据，`-check-trusted` 时可审计；
2. `@pure-safe` 函数可用于 CTFE，且默认参与常量折叠，编译期可验证不违反；
3. `@safe` 代码中禁止：裸指针算术、未检查 `cast`、`union` 字段读写、`@system` 调用（除显式 `@trusted` 块）。

---

## 6. 契约与类型不变量

原版：`in` / `out` / `invariant` 运行时才有，release 默认关闭，且与优化无联动。

D++ 增强：

1. **契约分三级**：`assert`（永远保留）、`in/out`（debug 保留，`-contracts=release` 可选保留）、
   `static_assert` + `assume`（编译期证明）；
2. **可静态证明的契约交给 CTFE**：若契约条件仅由编译期常量决定，违反即编译错误；
3. **不变量作用于类型而非实例**：`invariant` 对所有实例（栈、手动堆、GC）统一检查，
   消除原版 D "GC 对象不触发 invariant 检查"的不一致；
4. `invariant` 默认在 `@safe` 类型的构造/析构/公开方法前后检查，debug 构建中强制执行。

```d++
struct Money {
    long cents;
    invariant { assert(cents >= 0); }   // 统一生效，不因分配方式而跳过
}

void f(own Money m)
    in  { assert(m.cents < 1_000_000); }
    out (r) { assert(r >= 0); }
{ ... }
```

---

## 7. 类、结构体与多态

### 7.1 结构体（不变）

值类型主力，`struct` 语义与原版一致：栈优先、可 `scope`、可手动堆、可 GC（仅 `@usegc`）。

### 7.2 类（重设计）

原版 `class` 是隐式引用类型 + 隐式 GC，和 GC 历史绑定过深。D++：

- **`class` 不再是默认可 GC 引用类型**，必须显式绑定分配策略：

```d++
gcClass Animal      { ... }   // GC 管理，仅 @usegc 上下文可实例化
scopeClass Animal   { ... }   // 栈/作用域绑定，不得逃逸
ownsClass Animal    { ... }   // 手动堆 + own 所有权
```

- 若只想要多态，推荐 `struct` + `own`/`borrow` 指针 + 虚方法表（`interface` 保留）；
- `interface` 保留，但对实现类型要求"分配策略一致"，避免 `gcClass` 实现被无 GC 代码强转后出现生命周期漏洞；
- 禁止隐式 `class` → 裸指针 → 手工释放的写法（必须走 `destroy`）。

### 7.3 多态与动态分派

- 虚方法表（vtable）结构固定，进入稳定 ABI（§12）；
- 允许"静态分派"优先：`final`、模板化多态、`interface` 在 `@pure-safe` 下鼓励编译期解析；
- RTTI 可选：仅 `ownsClass` / `gcClass` 携带完整 RTTI，`scopeClass` 可裁剪（`-rtti=minimal`）。

---

## 8. 模板、CTFE、mixin、反射

### 8.1 模板诊断标准化

原版最痛的是模板报错。D++ 强制：

1. 编译器输出必须**根因在上、实例化栈在下**，栈超过 5 层折叠；
2. 允许模板声明 `@reason("...") if (!cond)`，失败时输出该说明而非内部符号名；
3. `@doc` 注解在实例化失败时作为提示一并打印。

```d++
template Sum(T...) if (allSatisfy!(isNumeric, T))
    @reason("Sum 只接受数值类型，收到了 %s") { ... }
```

### 8.2 CTFE 边界清晰化

| 规则 | 说明 |
|---|---|
| CTFE 默认无堆分配 | 编译期使用独立编译期分配器（`__ctfe_alloc`），不与运行时 GC 混用 |
| 禁止 CTFE 副作用逃逸 | 编译期不能修改运行时全局状态；CTFE 内 `static` 变量视为每次求值独立 |
| 三类操作显式区分 | 编译期求值（`enum`/`static if`）、代码生成（`mixin`）、反射（`__traits`），互不隐式转换 |
| CTFE 资源上限可配 | `-ctfe-steps=N`、`-ctfe-mem=M`，超限给出"看这里是哪一步炸了"的可读诊断 |

### 8.3 mixin 边界隔离

原版 `mixin("text")` 是纯文本粘贴，污染命名空间。D++：

1. **默认隔离**：`mixin` 引入的名字限制在 mixin 作用域内，需要导出需显式 `export`;
2. **结构化 mixin**：`mixin(ast!{ ... })` 接受 AST 片段，展开前做部分类型检查；
3. 禁止 mixin 生成 `import`、`module` 声明（防止结构性破坏）。

```d++
mixin(structured {
    int x;
    void bump() { x++; }
});                    // 名字默认不外泄

mixin(structured, export) { ... }   // 显式导出
```

### 8.4 反射双轨

| 类型 | 开销 | 启用方式 |
|---|---|---|
| 编译期反射（默认） | 零 | `__traits`、`std.traits` 系列 |
| 运行时反射 | 需 TypeInfo | 显式 `-rtti=full` 或类型标注 `@runtimeReflect` |

若不使用运行时反射，程序不链接 TypeInfo 运行时，二进制显著变小。

---

## 9. 数据竞争与 `shared`

原版 `shared` 基本只是"请你注意"的提示。D++ 把 `shared` 变成真实约束：

1. **共享可变访问必须经过同步原语**：对 `shared T` 的裸读写（无锁、非 atomic）在 `@safe` 下编译错误；
2. 提供内置原语：`atomic!T`、`Mutex`、`RwLock`、`channel`（不依赖 GC，用分配器）；
3. `shared` 与所有权结合：`shared own T` 表示"多线程共享 + 唯一持有"，跨线程传递必须 `move`
   且目标线程需完成"发布/获取"语义（编译器检查 `send`/`receive` 边界）；
4. `@pure-safe` 函数天然可跨线程调用，无需 `shared` 转换。

```d++
shared atomic!int counter;

void bump() @safe {
    counter.fetchAdd(1);      // 合法
    // counter = 5;           // 编译错误：裸写共享可变状态
}
```

---

## 10. 语法细节收紧

### 10.1 隐式转换

| 原版行为 | D++ |
|---|---|
| 数值窄化隐式转换允许 | 默认报错，需 `cast` 或 `to!`，`-Wnarrowing` 可降级为警告 |
| 指针/引用隐式互转较宽 | 禁止跨类别的隐式转换，`cast` 必须写目标类别 |
| `immutable` → 可变别名 | 已有检查保留并加强（与借用检查合并） |
| `null` 可赋值给任意指针 | 保留，但对 `own` 指针赋 `null` 视为"销毁"语义，需显式 |

### 10.2 字符串与数组

1. 字符串字面量类型 `immutable(char)[]`（与原版一致）；
2. **拼接不再隐式绑定 GC**：`a ~ b` 在无分配器上下文下报错；
   有分配器上下文时使用该分配器；`@usegc` 下回退到 GC 分配；
3. 提供三种字符串类型，语义明确：
   - `string`：GC/分配器分配的可变长字符串（`@usegc` 或带分配器）；
   - `StaticString!N`：栈上定长字符串；
   - `StringView`：借用视图，零分配，不可变长。
4. 数组切片默认带边界检查（`@safe` 内不可关闭）；`@system` 可关。

### 10.3 其它

- `auto` 推断保留，但 `own` / `borrow` / `shared` 修饰在 `auto` 下必须显式写（防止推断出意外所有权）；
- 属性（`@property`）保留，但去糖化规则统一，避免 `a.b()` / `a.b` 歧义；
- 保留 `unittest` 块，作用域内独立 no-gc 默认，便于在无 GC 环境下测核心逻辑。

---

## 11. 错误处理与异常

原版：异常对象在 GC 堆，可关闭异常但语义混乱。D++：

1. **异常可选**：`-exceptions=off` 时编译器拒绝 `throw`/`try`，改用 `Result!T` 或错误码；
2. **异常对象分配可指定**：默认 scope 分配（在抛出点所在栈帧外由运行时接管一段预分配缓冲），
   也可 `throw gcNew!MyError(...)`（仅 `@usegc`）；
3. **`Result!T, E` 一等支持**：
   ```d++
   Result!int, IoError readAll(borrow File f);
   ```
   编译期强制 `match` 或 `?` 传播（不引入异常路径），适合硬实时与无 GC 环境；
4. `assert` 与异常分离：`assert` 失败是程序缺陷（abort），`Result`/异常是预期错误。

---

## 12. ABI 与二进制分发

D 的老问题：编译器差异导致 D 代码二进制不互通。D++ 规定三类 ABI：

| ABI | 稳定性 | 用途 |
|---|---|---|
| C ABI | 永久稳定 | 与 C/C++ 互操作、系统调用 |
| D++ Simple ABI | 主版本内稳定（如 `dpp1`） | 值类型、简单结构、公开函数签名 |
| D++ Full ABI | 主版本内稳定但更严格 | 类布局、vtable、模板实例符号命名 |

具体规则：

1. **符号命名规则固定**（mangled name 由规范定义，不由编译器自由决定），
   不同编译器同主版本产出符号一致；
2. **模板实例化符号去重**：`Vec!int` 在 a.d 与 b.d 中实例化必须产出同名符号，
   避免原版"每个模块一份实例"导致的代码膨胀与 ODR 冲突；
3. **可见性三档**：`private`（不导出）、`internal`（模块内）、`public ABI`（进入 ABI），
   修改 `internal` 布局不算 ABI 破坏，修改 `public ABI` 布局必须换主版本；
4. **版本标记嵌入二进制**（`dpp_abi = 1`），加载时校验主版本，不匹配即明确报错而非静默崩；
5. 分配器 / 模板参数**不进入 ABI 签名**，只做编译期约束 —— 否则每个分配器组合都产生新符号。

---

## 13. 模块系统

原版 D：一个文件一个模块，无分区，循环 import 可编译，编译模型粗糙。D++：

1. **模块分区**：`module a.b : part1;`，同模块可分文件编译，符号归属同一模块作用域；
2. **接口文件**（`.dppi`）：只含声明，供增量编译与库分发，避免暴露实现；
3. **循环依赖静态拒绝**：`import` 图成环即编译错误，附带环路径；
4. **`import` 语义分级**：`import`（引入符号）、`import static`（仅具名）、
   `import("file")`（编译期字符串，保留），并新增 `import lazily`（延迟解析，加速编译）；
5. 模块级 `@usegc:` 是一个模块属性，不进入 ABI，仅影响本模块编译。

```d++
module math.stats : core;      // 分区
public import math.stats.core; // 对外聚合
```

---

## 14. 包管理与增量编译

### 14.1 内置包管理器（替代 dub 的碎片化）

- 统一元数据文件 `dpp.toml`：name / version / target / 依赖 / **能力标签**；
- **能力标签必须声明**，供依赖方编译期校验：

| 标签 | 含义 |
|---|---|
| `no-gc` | 完全不依赖 GC，可在最小运行时中使用 |
| `needs-usegc` | 内部存在 `@usegc`，调用方必须处于 `@usegc` 上下文 |
| `needs-rtti` | 依赖运行时反射 |
| `needs-exceptions` | 依赖异常机制 |
| `needs-io` | 依赖文件/网络 IO 运行时 |

- 依赖解析：语义版本 + lockfile；支持 vendoring；私有 registry 可配置；
- 编译缓存：按"源文件哈希 + 编译选项 + 能力标签"寻址，同输入复用产物。

### 14.2 增量编译模型

1. 编译器必须维护精确依赖图（import、mixin 源、CTFE 读取的文件）；
2. 修改文件仅重编译受影响子图；
3. **模板实例缓存**跨编译单元共享，避免重复实例化（同时保证 §12 的符号去重）；
4. `mixin` 读取的外部文件纳入依赖（原版常漏，导致改了模板文件不重编译）。

---

## 15. 运行时模块化与 GC 变体

### 15.1 运行时按组件裁剪

| 组件 | 是否默认 | 说明 |
|---|---|---|
| core（栈、scope、基础类型、C 互操作） | 是 | 最小内核 |
| 分配器框架 | 是 | 无分配器则只有栈 |
| 异常 | 否 | `-exceptions=on` 才链接 |
| GC | 否 | 仅 `@usegc` 代码触发链接 |
| 运行时反射 / TypeInfo | 否 | `-rtti` 才链接 |
| 同步原语 | 否 | 使用 `shared`/`atomic` 才链接 |
| IO / 文件 / 网络 | 否 | 显式 import 才链接 |

目标：嵌入式/极小程序可做到"几 KB 级"产物（无 GC、无异常、无反射）。

### 15.2 GC 变体

`@usegc` 之下不再只有单一全局 GC：

```d++
@usegc(region) void frame() {
    scope Region r;                 // 区域分配，帧结束批量回收
    auto v = gcNew!Vec(r, 1024);
}                                   // 零逐个回收，一次性释放

@usegc(generational) void longLived() { ... }
```

| 变体 | 特点 | 适用 |
|---|---|---|
| `default`（保守分代） | 停顿可接受，通用 | 常规 |
| `region` | 批量回收、低停顿 | 帧式处理、请求/响应 |
| `incremental` | 增量标记，低延迟 | 交互式 |
| `none` | 编译期禁止（等价默认） | 硬实时 |

GC 实现通过运行时接口注入（`GCInterface`），允许替换；接口契约进入稳定 ABI。

---

## 16. 迁移与兼容策略

原版 D 代码大量依赖隐式 GC，一次性断裂不可行。D++ 提供三档开关：

| 模式 | 行为 |
|---|---|
| `-legacy-d` | 恢复原版 D：默认 GC、`@nogc` 生效、`new T` 合法 |
| `-transition` | 默认无 GC，但**只警告不报错**，并对每处隐式 GC 给出"建议补 `@usegc`"的定位 |
| 默认（strict） | 默认无 GC，违反即编译错误 |

桥接模块（Bridge）方案：

```d++
// 老库包装：外部保持安全接口，内部集中开启 GC
module bridge.legacy;
@usegc:

public string legacyFormat(int x) { ... }     // 内部用 GC

// 新代码（无 GC）只能通过受限接口调用，且结果必须立即转为 StringView 或拷贝到分配器
public StringView legacyFormatView(int x) @usegc { ... }
```

要点：
- 桥模块内 `@usegc` 的产物**不得以 GC 引用形式泄漏**到无 GC 调用方，编译器强制要求
  "GC 引用不跨 `@usegc` 边界"，只能转成值、View 或拷贝；
- 弃用路径给明确警告周期（`-Wdeprecated`），分版本推进。

---

## 17. 设计代价与权衡

| 改进点 | 收益 | 代价 |
|---|---|---|
| 默认无 GC + `@usegc` | 硬实时可用、二进制小、无隐式停顿 | 老代码迁移量大；写脚本要标 `@usegc` |
| `own`/`borrow` 所有权 | 静态排除悬垂与 double-free | 语法变重，学习曲线明显变陡 |
| 语言级分配器 | 容器不偷偷分配 GC，可控内存 | 库作者需写分配器感知 API，双份实现 |
| 四档安全层级 | 更强的优化依据与审计能力 | `@pure-safe` 的判定规则复杂，易误判 |
| 契约 CTFE 化 | 编译期消除部分缺陷 | 编译时间上升 |
| 结构化 mixin | 减少命名污染 | 限制部分"自由文本魔法"用法 |
| 稳定版本化 ABI | 二进制可分发、库可预编译 | 编译器维护成本高，规范需长期冻结 |
| 模块分区 + `.dppi` | 增量编译快 | 工程上手成本、工具链需同步支持 |
| 运行时模块化 | 嵌入式可用 | 标准库需多配置测试矩阵 |
| 分层迁移 | 老项目可渐进 | 三档模式长期维护，测试负担 |

---

## 18. 里程碑（建议）

| 阶段 | 内容 | 验证标准 |
|---|---|---|
| M0 规范冻结 | §2、§3 定稿（GC 与分配语义） | 能写出 100 行无 GC 程序并跑通 |
| M1 Core 子集 | 默认无 GC + scope + 基础分配器，不含所有权 | Core 库（容器、字符串）可在最小运行时运行 |
| M2 安全层 | `@pure-safe`、契约 CTFE 化、边界检查 | `@safe` 下 fuzz 无内存错误 |
| M3 所有权 | `own`/`borrow` + escape 分析 | 悬垂用例全部编译期拒绝 |
| M4 ABI | 版本化 ABI + 符号去重 | 两编译器同主版本产物可互链 |
| M5 工具链 | 包管理器、增量编译、模板诊断 | 中型项目增量编译 < 全量 30% |
| M6 GC 可选 | `@usegc` 全功能 + 区域/增量 GC | 老 D 项目 `-legacy-d` 可编译 |

---

## 附录 A：最小示例（无 GC 全链路）

```d++
module demo.app;
// 默认 no-gc

struct Node {
    int value;
    own Node* next;      // 独占链表，手动管理
}

own Node* build(borrow int[] data, Alloc a) {
    own Node* head = null;
    foreach (v; data) {
        auto n = allocNew!Node(a, value: v, next: head);
        head = n;         // move 语义
    }
    return head;
}

void freeAll(own Node* head) {
    while (head !is null) {
        auto next = head.next;   // move 出
        destroy(head);
        head = next;
    }
}

void main() @safe {
    scope int[4] data = [1, 2, 3, 4];
    scope PoolAlloc a;
    auto list = build(data[], a);
    freeAll(list);
}
```

上面全链路不含任何 GC 操作，也不需链接 GC 运行时。

---

## 附录 B：术语表

| 术语 | 含义 |
|---|---|
| no-gc 上下文 | 编译器默认状态，禁止一切 GC 分配 |
| `@usegc` | 显式许可 GC 分配的注解，可作用于函数/模块/块 |
| `own` | 独占所有权引用，作用域结束或 move 后失去 |
| `borrow` | 借用引用，不可延长生命周期、不可转移 |
| `scope` | 生命周期绑定当前作用域 |
| D++ Simple/Full ABI | 版本化稳定 ABI 的两个层级 |
| 能力标签 | 包元数据中声明 GC/异常/RTTI/IO 依赖的字段 |
| 桥接模块 | 集中承载 `@usegc`、对外暴露安全接口的迁移用模块 |

---

*本文档为草案，规则编号与语法关键字可能在 M0 阶段调整。*