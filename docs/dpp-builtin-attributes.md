# D++ 内置属性标识符

D++ 在 `@属性`、`[[属性]]` 以及裸属性前缀三种写法下识别以下标识符，并通过版本化、
带长度前缀的内部 UDA 标记（`__dlangplus_attr_v2__:`）传递给前端语义和 LLVM 代码
生成。属性参数支持字符串、整数和布尔字面量，参数可包含分隔符、NUL 和任意字节。

| 标识符 | 作用 | 实现 / 限制 |
|---|---|---|
| `_Dlangplus_Inline_` | 强制内联函数 | 设置 `alwaysinline` 与 D 前端 `PINLINE::always` |
| `_Dlangplus_unInline_` | 禁止内联函数 | 设置 `noinline` 与 `PINLINE::never` |
| `_Dlangplus_Pure_` | 无条件按纯函数优化 | LLVM `memory(read)`（类似 `[[gnu::pure]]`） |
| `_Dlangplus_Const_` | 无条件按常量函数优化 | LLVM `memory(none)`（类似 `[[gnu::const]]`）；Debug 下用 D 纯度检查验证函数体，不修改函数名修饰 |
| `_Dlangplus_noDiscard_` / `[[nodiscard]]` | 忽略返回值或标记类型的值时告警 | 类似 C++20 `nodiscard`，支持函数返回值和 struct/union/class/enum 类型；可用 `cast(void)` 显式忽略，需开启 `-wi` 显示警告；警告保留源码中的原始属性拼写 |
| `_Dlangplus_unnull_` | 指针永不为空 | 指针参数加 LLVM `nonnull`；局部指针初始化后生成 `llvm.assume(ptr != null)`；全局和局部指针的 load 附加 LLVM `!nonnull` 元数据 |
| `_Dlangplus_RestrictPoint_` | 指针不存在别名 | 指针参数加 LLVM `noalias`；参数、切片参数与局部指针之间生成 `separate_storage` 假设；全局变量保留校验，不伪造优化 |
| `_Dlangplus_Used_` | 强制保留符号 | 加入 `llvm.used`（函数、全局变量） |
| `_Dlangplus_PackedStruct_` | 紧凑结构体（无填充） | 结构体及成员按 `pack(1)` 布局，等价于逐成员 `align(1)` 的紧凑布局 |
| `_Dlangplus_noAlias_` | 返回值不别名输入指针 | 指针返回值加 LLVM `noalias` 返回属性 |
| `_Global_` | 函数内声明视为全局变量赋值 | 函数内 `_Global_ x = expr;` 强制绑定到当前模块作用域的同名变量，绕过局部遮蔽；支持模板实例化和 `_Global_;` 空语句；目标不存在或不是变量时报错 |
| `__llvmattribute__("key"[, "value"])` | 直接传递 LLVM 属性 | 支持类型化字面量参数；校验 LLVM 属性名、函数/参数适用性以及整数/`memory` 值；未知或不支持的属性报错 |

`_Global_` 示例：

```d
int g = 1;
void f() {
    int g = 2;           // 局部遮蔽
    _Global_ g = 3;      // 写入模块级 g，而不是局部 g
    _Global_;            // 允许作为空语句出现
}
```

`__llvmattribute__` 支持常见函数属性（如 `nounwind`、`memory`、`target-cpu`）、
参数属性（如 `align`、`alignstack`、`nonnull`、`dereferenceable`）和整数/布尔字面量，
例如 `__llvmattribute__("memory", "none")` 或
`__llvmattribute__("align", 16)`。类型属性（`byval` 等）和未知属性会在诊断中拒绝。
