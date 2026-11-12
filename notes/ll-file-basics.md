# `.ll` 文件基础：结构与读法

本文以 `ir-lab/t1.c` 的实际编译产物 `t1.O0.ll` 为例，说明 LLVM IR 文本文件的基本结构和读法。

- 环境：Ubuntu 24.04，自行构建的 clang 23.1.5（Release + assertions）
- 源文件：`ir-lab/t1.c`
- 产物：`ir-lab/t1.O0.ll`、`ir-lab/t1.O0.optnone.ll`

```c
int add(int a, int b) { return a + b; }
int max(int a, int b) { return a > b ? a : b; }
int sum(int n) {
  int s = 0;
  for (int i = 1; i <= n; i++) s += i;
  return s;
}
```

```bash
clang -O0 -Xclang -disable-O0-optnone -S -emit-llvm t1.c -o t1.O0.ll
clang -O0 -S -emit-llvm t1.c -o t1.O0.optnone.ll
```

## 生成命令的参数解读

```bash
clang -O0 -Xclang -disable-O0-optnone -S -emit-llvm t1.c -o t1.O0.ll
```

| 参数 | 含义 |
| --- | --- |
| `clang` | 编译器驱动程序。它本身不编译，负责解析命令行，再调用内部真正的编译器前端 `clang -cc1` |
| `-O0` | 不做优化。前端做最直白的翻译：每个局部变量和参数都在栈上占一个槽位，每次使用都重新读内存 |
| `-Xclang <参数>` | 把紧跟的**一个**参数原样传给 `clang -cc1`。有些选项只有 cc1 认识，驱动程序不直接接受，必须用它转交 |
| `-disable-O0-optnone` | cc1 的选项：`-O0` 时不要给函数加 `optnone` 属性 |
| `-S` | 只编译，不汇编不链接，输出文本形式 |
| `-emit-llvm` | 输出 LLVM IR，而不是本机汇编或目标文件 |
| `t1.c` | 输入的源文件 |
| `-o t1.O0.ll` | 输出文件名 |

### `-S` 和 `-emit-llvm` 的组合

这两个参数配合决定输出什么：

| 命令 | 输出 |
| --- | --- |
| `clang -S t1.c` | 本机汇编 `t1.s` |
| `clang -S -emit-llvm t1.c` | 文本 IR `t1.ll` |
| `clang -c t1.c` | 本机目标文件 `t1.o` |
| `clang -c -emit-llvm t1.c` | 二进制 IR `t1.bc` |

### 为什么需要 `-Xclang -disable-O0-optnone`

`-O0` 默认会给每个函数加两个属性：`noinline` 和 `optnone`。`optnone` 的意思是所有优化 pass 都跳过这个函数。

这对正常编译没有影响，因为 `-O0` 本来就不优化。但学习时的流程是「先用 clang 生成未优化的 IR，再用 `opt` 手动跑某个 pass 观察效果」，带着 `optnone` 的话，`opt` 会跳过所有函数，输出和输入完全一样，而且不报任何错。

加上 `-Xclang -disable-O0-optnone` 后，属性里只剩 `noinline`，后续的 `opt -passes=mem2reg` 才能生效。第 3 节有两份文件的对比。

验证方法：

```bash
opt -passes=mem2reg -S t1.O0.optnone.ll | grep -c alloca    # 7，一个没少
opt -passes=mem2reg -S t1.O0.ll         | grep -c alloca    # 0，全部消除
```

### 查看驱动程序实际调用了什么

加 `-v` 可以看到 `clang` 驱动最终拼出的那条 `clang -cc1 ...` 命令，里面能找到 `-disable-O0-optnone`：

```bash
clang -v -O0 -Xclang -disable-O0-optnone -S -emit-llvm t1.c -o t1.O0.ll
```

## 1. `.ll` 是什么

`.ll` 是 LLVM IR 的文本形式，纯 ASCII，可以直接用编辑器读写。同一份 IR 还有二进制形式 `.bc`（bitcode），两者可以无损互转：

```bash
llvm-as  t1.O0.ll -o t1.bc     # 文本 → bitcode
llvm-dis t1.bc    -o t1.ll     # bitcode → 文本
```

一个 `.ll` 文件对应一个 Module，也就是一个编译单元（一个 `.c` 文件）。

## 2. 整体结构

`t1.O0.ll` 从上到下分五部分：

| 部分 | 内容 | 在 `t1.O0.ll` 中 |
| --- | --- | --- |
| 文件头 | 来源文件、目标平台 | `source_filename`、`target datalayout`、`target triple` |
| 函数定义 | 每个函数一个 `define ... { ... }` | `@add`、`@max`、`@sum` |
| 属性组 | 函数属性的集中定义 | `attributes #0 = { ... }` |
| 具名元数据 | 模块级附加信息 | `!llvm.module.flags`、`!llvm.ident` |
| 元数据节点 | 被引用的元数据内容 | `!0` 到 `!6` |

层次关系：Module 包含 Function，Function 包含 BasicBlock，BasicBlock 包含 Instruction。

## 3. 注释

**分号 `;` 到行尾是注释，不影响程序。** 文件里有三种注释，都是打印器自动加的：

```llvm
; ModuleID = 't1.c'                                  ← 模块标识
; Function Attrs: noinline nounwind uwtable          ← 函数属性的回显
cond.true:                                        ; preds = %entry   ← 前驱块提示
```

### `optnone` 到底在哪里

`; Function Attrs:` 这一行只是回显，真正的属性定义在文件末尾的 `attributes #0 = { ... }`，函数通过定义行末尾的 `#0` 引用它。

对比两份文件：

```bash
diff t1.O0.ll t1.O0.optnone.ll
```

只有 4 行不同：3 行注释，加上 1 行真正起作用的属性组定义。

```llvm
attributes #0 = { noinline nounwind uwtable ... }            ; t1.O0.ll
attributes #0 = { noinline nounwind optnone uwtable ... }    ; t1.O0.optnone.ll
```

函数体完全一样。`optnone` 的作用是让所有优化 pass 跳过这个函数，所以带 `optnone` 的文件后面跑 `opt -passes=mem2reg` 不会有任何变化，也不报错。

## 4. 名字：`@`、`%`、`!`、`#`

| 前缀 | 含义 | 例子 |
| --- | --- | --- |
| `@` | 全局名字：函数、全局变量 | `@add`、`@sum` |
| `%` | 局部名字：函数内的值、基本块 | `%a`、`%a.addr`、`%0`、`%for.cond` |
| `!` | 元数据 | `!5`、`!llvm.loop` |
| `#` | 属性组 | `#0` |

局部名字有两种：

- **有名字的**：`%a`、`%a.addr`、`%cmp`、`%add`、`%inc`。clang 按源码里的变量名或指令的用途起的名。
- **编号的**：`%0`、`%1`、`%2`。没有名字的临时值，在每个函数内按出现顺序从 0 开始编号。

clang 起名的规律：

| 名字 | 来源 |
| --- | --- |
| `%a`、`%b`、`%n` | 函数参数，直接用源码里的参数名 |
| `%a.addr`、`%n.addr` | 参数对应的栈槽，参数名加 `.addr` |
| `%s`、`%i` | 局部变量的栈槽，直接用变量名 |
| `%cmp`、`%add`、`%inc` | 比较、加法、自增的结果 |
| `%cond` | 三目运算符 `?:` 的结果 |

注意 `%s` 是变量 `s` 的**地址**，不是它的值。要得到值必须 `load`。

### 为什么有的资料里全是数字编号

同一段代码，用 Ubuntu 自带的 clang 18 编译，输出是这样的：

```llvm
define dso_local i32 @add(i32 noundef %0, i32 noundef %1) #0 {
  %3 = alloca i32, align 4
```

原因：发行版的 clang 是不带断言的 Release 构建，默认丢弃值的名字以节省内存；我自己构建的 clang 开了 `LLVM_ENABLE_ASSERTIONS=ON`，默认保留名字。两者语义完全相同，只是可读性不同。

发行版 clang 想保留名字，加 `-fno-discard-value-names`。

全数字编号时的规则：参数先占号，然后每个基本块和每条有结果的指令依次占号。两个参数是 `%0`、`%1`，入口基本块占 `%2`，所以第一条指令是 `%3`。

## 5. 类型

| 类型 | 含义 | 对应 C |
| --- | --- | --- |
| `i32` | 32 位整数 | `int`、`unsigned` |
| `i1` | 1 位整数 | 比较结果、布尔值 |
| `ptr` | 指针，不记录指向的类型 | 所有指针 |
| `label` | 基本块标号 | 无 |
| `void` | 无返回值 | `void` |

两条要点：

- **整数类型不分有符号和无符号。** `int` 和 `unsigned` 都是 `i32`，符号体现在操作上，例如 `icmp sgt`（有符号大于）和 `icmp ugt`（无符号大于）。
- **每个操作数都带类型，没有隐式转换。** 类型不匹配的 IR 不合法。

## 6. 函数定义行

```llvm
define dso_local i32 @add(i32 noundef %a, i32 noundef %b) #0 {
```

| 片段 | 含义 |
| --- | --- |
| `define` | 函数定义。只有声明没有函数体时是 `declare` |
| `dso_local` | 符号在本模块内解析，给链接器的提示 |
| `i32` | 返回类型 |
| `@add` | 函数名 |
| `i32 noundef %a` | 参数：类型 `i32`，名字 `%a`；`noundef` 表示传入的不会是未定义值 |
| `#0` | 引用 0 号属性组 |

## 7. 基本块与标号

基本块是一段顺序执行的指令：只能从开头进入，只能从末尾离开。它以标号开头，以终结指令结尾。

```llvm
cond.true:                                        ; preds = %entry
  %2 = load i32, ptr %a.addr, align 4
  br label %cond.end
```

- `cond.true:` 是标号。引用它时写成 `label %cond.true`。
- `; preds = %entry` 是注释，说明哪些块会跳到这里。
- 最后一条必须是终结指令，本文件里出现的有 `br` 和 `ret`。
- **没有「顺序落入下一个块」。** 即使下一个块紧挨着，也必须显式 `br`。例如 `sum` 的 `entry` 块末尾有 `br label %for.cond`。

三个函数的基本块：

| 函数 | 基本块 |
| --- | --- |
| `add` | `entry` |
| `max` | `entry`、`cond.true`、`cond.false`、`cond.end` |
| `sum` | `entry`、`for.cond`、`for.body`、`for.inc`、`for.end` |

## 8. 指令

通用格式：

```
%结果名 = 操作码 [标记] 类型 操作数, 操作数
%add    = add    nsw   i32  %0,     %1
```

没有结果的指令（`store`、`br`、`ret`）前面没有 `%x =`。

本文件出现的全部指令：

| 指令 | 实例 | 含义 | 类比 |
| --- | --- | --- | --- |
| `alloca` | `%a.addr = alloca i32, align 4` | 在栈上分配一个 `i32` 的空间，结果是它的地址 | 声明局部变量，结果相当于 `&a` |
| `store` | `store i32 %a, ptr %a.addr, align 4` | 把值 `%a` 写到地址 `%a.addr` | `mov [rbp-4], edi` |
| `load` | `%0 = load i32, ptr %a.addr, align 4` | 从地址 `%a.addr` 读一个 `i32` | `mov eax, [rbp-4]` |
| `add` | `%add = add nsw i32 %0, %1` | 32 位加法 | `a + b` |
| `icmp` | `%cmp = icmp sgt i32 %0, %1` | 整数比较，结果是 `i1` | `a > b` |
| `br`（条件） | `br i1 %cmp, label %cond.true, label %cond.false` | 条件为真去第一个标号，否则去第二个 | `if (c) goto A; else goto B;` |
| `br`（无条件） | `br label %cond.end` | 直接跳转 | `goto` |
| `phi` | `%cond = phi i32 [ %2, %cond.true ], [ %3, %cond.false ]` | 按来源块选值 | 见第 10 节 |
| `ret` | `ret i32 %add` | 返回 | `return` |

补充说明：

- `store` 的顺序是「值在前，地址在后」。
- `align 4` 是内存访问的对齐要求，单位字节。
- `nsw` 是 No Signed Wrap：承诺这次加法不会有符号溢出。来源是 C 标准规定有符号溢出为未定义行为。
- `icmp` 的谓词：`sgt` 有符号大于，`sle` 有符号小于等于。`s` 开头是有符号，`u` 开头是无符号，`eq`、`ne` 不分符号。

## 9. 逐行对照：`add`

```llvm
define dso_local i32 @add(i32 noundef %a, i32 noundef %b) #0 {
entry:
  %a.addr = alloca i32, align 4          ; 给参数 a 开栈槽
  %b.addr = alloca i32, align 4          ; 给参数 b 开栈槽
  store i32 %a, ptr %a.addr, align 4     ; 把传入的 a 存进栈槽
  store i32 %b, ptr %b.addr, align 4     ; 把传入的 b 存进栈槽
  %0 = load i32, ptr %a.addr, align 4    ; 读 a
  %1 = load i32, ptr %b.addr, align 4    ; 读 b
  %add = add nsw i32 %0, %1              ; a + b
  ret i32 %add                           ; return
}
```

参数先存进栈再读出来，看似多余。这是 `-O0` 的翻译策略：**每个变量都放在内存里，每次使用都重新 `load`，每次修改都 `store` 回去。** 前端不做任何分析，保证翻译绝对正确，优化留给后面的 pass。

## 10. 逐行对照：`max` 与 `phi`

```llvm
define dso_local i32 @max(i32 noundef %a, i32 noundef %b) #0 {
entry:
  %a.addr = alloca i32, align 4
  %b.addr = alloca i32, align 4
  store i32 %a, ptr %a.addr, align 4
  store i32 %b, ptr %b.addr, align 4
  %0 = load i32, ptr %a.addr, align 4
  %1 = load i32, ptr %b.addr, align 4
  %cmp = icmp sgt i32 %0, %1                           ; a > b ?
  br i1 %cmp, label %cond.true, label %cond.false      ; 真去 cond.true，假去 cond.false

cond.true:                                             ; a > b 时走这里
  %2 = load i32, ptr %a.addr, align 4                  ; 读 a
  br label %cond.end

cond.false:                                            ; a <= b 时走这里
  %3 = load i32, ptr %b.addr, align 4                  ; 读 b
  br label %cond.end

cond.end:                                              ; 两条路汇合
  %cond = phi i32 [ %2, %cond.true ], [ %3, %cond.false ]
  ret i32 %cond
}
```

控制流：

```
            entry
           /     \
     cond.true  cond.false
           \     /
           cond.end
```

### `phi` 是什么

LLVM IR 是 SSA（静态单赋值）形式：**每个 `%` 名字只能被定义一次。** 那么在两条路径汇合的地方，「三目表达式的结果」到底是 `%2` 还是 `%3`？`phi` 回答这个问题：

```llvm
%cond = phi i32 [ %2, %cond.true ], [ %3, %cond.false ]
```

读法：方括号里是「值，来源块」。如果控制流是从 `cond.true` 跳过来的，`%cond` 取 `%2`；如果是从 `cond.false` 跳过来的，取 `%3`。

规则：

- `phi` 必须在基本块的最前面。
- 每个前驱块恰好对应一项。
- `phi` 不是真实的机器指令，后端会把它变成寄存器间的 `mov` 或 `cmov`。

### 为什么 `-O0` 下 `max` 就有 `phi`

`-O0` 的原则是变量走内存，照理不需要 `phi`。但 `a > b ? a : b` 的结果是一个没有名字、不能取地址的临时值，前端不给它分配栈槽，直接用 `phi` 合并。

对比：`sum` 里的 `s` 和 `i` 是有名字的变量，全程走 `alloca`、`store`、`load`，一个 `phi` 都没有。

## 11. 逐行对照：`sum` 与循环

```llvm
define dso_local i32 @sum(i32 noundef %n) #0 {
entry:
  %n.addr = alloca i32, align 4          ; 参数 n 的栈槽
  %s = alloca i32, align 4               ; 变量 s 的栈槽
  %i = alloca i32, align 4               ; 变量 i 的栈槽
  store i32 %n, ptr %n.addr, align 4
  store i32 0, ptr %s, align 4           ; s = 0
  store i32 1, ptr %i, align 4           ; i = 1
  br label %for.cond

for.cond:                                ; 循环条件：i <= n ?
  %0 = load i32, ptr %i, align 4
  %1 = load i32, ptr %n.addr, align 4
  %cmp = icmp sle i32 %0, %1
  br i1 %cmp, label %for.body, label %for.end

for.body:                                ; 循环体：s += i
  %2 = load i32, ptr %i, align 4
  %3 = load i32, ptr %s, align 4
  %add = add nsw i32 %3, %2
  store i32 %add, ptr %s, align 4
  br label %for.inc

for.inc:                                 ; 自增：i++
  %4 = load i32, ptr %i, align 4
  %inc = add nsw i32 %4, 1
  store i32 %inc, ptr %i, align 4
  br label %for.cond, !llvm.loop !5      ; 跳回循环条件

for.end:                                 ; 循环结束
  %5 = load i32, ptr %s, align 4
  ret i32 %5                             ; return s
}
```

C 的 `for (init; cond; inc) body` 被拆成固定的四块：

| C 的部分 | 基本块 |
| --- | --- |
| `int i = 1`（初始化） | `entry` 的末尾 |
| `i <= n`（条件） | `for.cond` |
| `s += i`（循环体） | `for.body` |
| `i++`（自增） | `for.inc` |
| 循环之后 | `for.end` |

控制流：

```
entry
  |
  v
for.cond <-----------+
  |        \         |
  v         v        |
for.body   for.end   |
  |                  |
  v                  |
for.inc -------------+
```

**循环在 IR 里没有专门的语法，就是一条往回跳的 `br`。** `for.cond` 的注释 `; preds = %for.inc, %entry` 说明它有两个前驱：第一次从 `entry` 进来，之后每轮从 `for.inc` 绕回来。

`!llvm.loop !5` 是附加在这条跳转上的元数据，用来给循环挂提示信息，不影响执行。

## 12. 属性组

```llvm
attributes #0 = { noinline nounwind uwtable "frame-pointer"="all" ... "target-cpu"="x86-64" ... }
```

三个函数共用同一组属性，所以只定义一次，各自用 `#0` 引用。

| 属性 | 含义 |
| --- | --- |
| `noinline` | 不要内联这个函数。`-O0` 自动添加 |
| `nounwind` | 函数不会抛异常 |
| `uwtable` | 需要生成栈展开表 |
| `optnone` | 所有优化 pass 跳过这个函数。`-O0` 自动添加，`-Xclang -disable-O0-optnone` 可去掉 |
| `"frame-pointer"="all"` | 所有函数保留帧指针 |
| `"target-cpu"="x86-64"` | 面向的 CPU 型号 |
| `"target-features"="+cmov,+sse2,..."` | 可以使用的指令集扩展 |

没有引号的是 LLVM 内置属性，带引号的是字符串属性，主要给后端看。

## 13. 元数据

`!` 开头的都是元数据。它们是附加信息，删掉不影响程序的行为。

```llvm
!llvm.module.flags = !{!0, !1, !2, !3}       ; 模块级标志
!llvm.ident = !{!4}                          ; 编译器标识

!0 = !{i32 8, !"PIC Level", i32 2}           ; 位置无关代码
!1 = !{i32 7, !"PIE Level", i32 2}           ; 位置无关可执行文件
!2 = !{i32 7, !"uwtable", i32 2}
!3 = !{i32 7, !"frame-pointer", i32 2}
!4 = !{!"clang version 23.1.5 (...)"}        ; 由哪个编译器生成
!5 = distinct !{!5, !6}                      ; sum 里那个循环的标识
!6 = !{!"llvm.loop.mustprogress"}            ; 循环的提示
```

初学阶段可以跳过，知道它们是什么即可。加了 `-g` 之后调试信息也是用元数据表示的，那时文件会长很多。

## 14. 文件头

```llvm
source_filename = "t1.c"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
```

`target triple` 是目标平台：架构 `x86_64`，厂商 `unknown`，系统 `linux`，环境 `gnu`。

`target datalayout` 描述目标机器的数据布局，用 `-` 分隔：

| 片段 | 含义 |
| --- | --- |
| `e` | 小端 |
| `m:e` | 符号名修饰规则为 ELF 风格 |
| `p270:32:32` 等 | 270、271、272 号地址空间里指针的大小和对齐 |
| `i64:64` | `i64` 按 64 位对齐 |
| `i128:128` | `i128` 按 128 位对齐 |
| `f80:128` | 80 位浮点（x87 `long double`）按 128 位对齐 |
| `n8:16:32:64` | CPU 原生支持的整数宽度 |
| `S128` | 栈按 128 位对齐 |

优化器计算结构体偏移、类型大小时依据的就是这一行。

## 15. 读 `.ll` 文件的步骤

1. 先看 `target triple`，确认目标平台。
2. 找到要看的 `define`，从定义行读出返回类型和参数。
3. 把函数切成基本块，看每个块最后的 `br` 或 `ret`，画出控制流图。
4. 在 `entry` 块里找 `alloca`，列出每个栈槽对应哪个变量。
5. 逐块读指令：`load` 是读变量，`store` 是写变量，其余是计算。
6. 遇到 `phi`，看每一项来自哪个前驱块。

## 16. 下一步

`t1.O0.ll` 里满是 `alloca`、`store`、`load`。跑一遍 mem2reg 把栈槽提升成 SSA 值：

```bash
opt -passes=mem2reg -S t1.O0.ll -o t1.ssa.ll
```

预期变化：所有 `alloca`、`store`、`load` 消失；`sum` 的 `for.cond` 块开头出现两个 `phi`，分别对应 `s` 和 `i`。