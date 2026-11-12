# 从 `-O0` 到汇编：同一段代码的四个形态

本文记录 `ir-lab/t1.c` 经过 mem2reg、O2 优化、后端代码生成之后的变化，全部基于实际产物。`.ll` 文件的基本读法见 [ll-file-basics.md](ll-file-basics.md)。

- 环境：Ubuntu 24.04，自行构建的 LLVM 23.1.5（Release + assertions）
- 产物：`ir-lab/` 下的 `t1.O0.ll`、`t1.ssa.ll`、`t1.O2.ll`、`t1.s`

## 1. 全景

```
t1.c ──clang -O0──> t1.O0.ll ──opt mem2reg──> t1.ssa.ll
                        │
                        └──opt default<O2>──> t1.O2.ll ──llc──> t1.s
```

```bash
clang -O0 -Xclang -disable-O0-optnone -S -emit-llvm t1.c -o t1.O0.ll
opt -passes=mem2reg      -S t1.O0.ll -o t1.ssa.ll
opt -passes='default<O2>' -S t1.O0.ll -o t1.O2.ll
llc t1.O2.ll -o t1.s
```

| 文件 | 由谁生成 | 形态 |
| --- | --- | --- |
| `t1.O0.ll` | 前端 clang | 变量全在栈上，靠 `alloca`、`store`、`load` 读写 |
| `t1.ssa.ll` | 中端 opt，只跑 mem2reg | 变量变成 SSA 值，合并处用 `phi` |
| `t1.O2.ll` | 中端 opt，完整 O2 管线 | 充分优化后的 IR |
| `t1.s` | 后端 llc | x86-64 汇编 |

### 命令参数

| 参数 | 含义 |
| --- | --- |
| `opt` | 中端驱动：读入 IR，跑指定的 pass，输出 IR |
| `-passes=mem2reg` | 要跑的 pass。多个 pass 用逗号连接，按顺序执行 |
| `-passes='default<O2>'` | 标准 O2 管线的别名。单引号必须加，否则 shell 会把 `<` `>` 当成重定向 |
| `-S` | 输出文本 IR。不加则输出 bitcode |
| `llc` | 后端驱动：把 IR 编译成目标机器的汇编 |

### 指令条数的变化

| 函数 | `t1.O0.ll` | `t1.ssa.ll` | `t1.O2.ll` |
| --- | --- | --- | --- |
| `add` | 8 | 2 | 2 |
| `max` | 14 | 6 | 2 |
| `sum` | 22 | 10 | 15，但没有循环 |

`sum` 在 O2 之后指令反而比 SSA 版本多，但循环没有了：原来要执行 n 轮，现在固定执行十几条指令。**指令条数不等于执行代价。**

## 2. mem2reg：从栈槽到 SSA

mem2reg 把「只被 `load` 和 `store` 直接使用」的 `alloca` 提升成 SSA 值：

- 每个 `load` 换成当时变量里存着的那个值
- `store` 和 `alloca` 删掉
- 一个变量在汇合点上可能有多个不同的值时，插入 `phi`

### `add`

```llvm
; 之前（t1.O0.ll）                         ; 之后（t1.ssa.ll）
entry:                                     entry:
  %a.addr = alloca i32, align 4              %add = add nsw i32 %a, %b
  %b.addr = alloca i32, align 4              ret i32 %add
  store i32 %a, ptr %a.addr, align 4
  store i32 %b, ptr %b.addr, align 4
  %0 = load i32, ptr %a.addr, align 4
  %1 = load i32, ptr %b.addr, align 4
  %add = add nsw i32 %0, %1
  ret i32 %add
```

`%0` 是从 `%a.addr` 读出来的，而 `%a.addr` 里存的就是 `%a`，所以 `%0` 直接换成 `%a`。6 条内存操作全部消失。

### `max`

```llvm
entry:
  %cmp = icmp sgt i32 %a, %b
  br i1 %cmp, label %cond.true, label %cond.false

cond.true:                                        ; preds = %entry
  br label %cond.end

cond.false:                                       ; preds = %entry
  br label %cond.end

cond.end:                                         ; preds = %cond.false, %cond.true
  %cond = phi i32 [ %a, %cond.true ], [ %b, %cond.false ]
  ret i32 %cond
```

`phi` 在 `-O0` 时就有，变化在它的操作数：原来是 `[ %2, ... ], [ %3, ... ]`，`%2` 和 `%3` 是两个分支里各自 `load` 出来的值；现在直接是 `%a` 和 `%b`。

`cond.true` 和 `cond.false` 变成了只有一条跳转的空块。mem2reg 只管提升变量，不整理控制流，这两个空块要等 `simplifycfg` 之类的 pass 来清理。

### `sum`

```llvm
entry:
  br label %for.cond

for.cond:                                         ; preds = %for.inc, %entry
  %s.0 = phi i32 [ 0, %entry ], [ %add, %for.inc ]
  %i.0 = phi i32 [ 1, %entry ], [ %inc, %for.inc ]
  %cmp = icmp sle i32 %i.0, %n
  br i1 %cmp, label %for.body, label %for.end

for.body:                                         ; preds = %for.cond
  %add = add nsw i32 %s.0, %i.0
  br label %for.inc

for.inc:                                          ; preds = %for.body
  %inc = add nsw i32 %i.0, 1
  br label %for.cond, !llvm.loop !5

for.end:                                          ; preds = %for.cond
  ret i32 %s.0
```

3 条 `alloca`、5 条 `store`、6 条 `load` 变成了 2 个 `phi`。

| phi | 对应变量 | 从 `entry` 来 | 从 `for.inc` 绕回来 |
| --- | --- | --- | --- |
| `%s.0` | `s` | `0`，即 `s = 0` | `%add`，即本轮的 `s + i` |
| `%i.0` | `i` | `1`，即 `i = 1` | `%inc`，即 `i + 1` |

要点：

- **`phi` 出现在循环头 `for.cond`。** 它有两个前驱：第一次从 `entry` 进来，之后每轮从 `for.inc` 绕回来。`s` 和 `i` 在这两条路上的值不同，所以各需要一个 `phi`。
- **`n` 没有 `phi`。** 它在函数里从没被修改过，任何地方的值都是参数 `%n`。
- **`%s.0` 引用了文本上在它后面才定义的 `%add`。** 这是合法的：`phi` 的每一项只要求「沿那条边到达时，值已经算出来了」。从 `for.inc` 回来时，`%add` 已经在 `for.body` 里算过了。
- **返回的是 `%s.0`。** 循环条件不满足时从 `for.cond` 直接到 `for.end`，此时 `s` 的值就是循环头上的 `%s.0`。n 小于 1 时循环一次不执行，返回的正是初值 0。
- **名字的来历。** `%s.0` 是 mem2reg 起的：原来栈槽叫 `%s`，提升后的第一个值叫 `%s.0`。

### 对照：带 `optnone` 的文件

```bash
opt -passes=mem2reg -S t1.O0.optnone.ll -o t1.ssa.optnone.ll
diff t1.O0.optnone.ll t1.ssa.optnone.ll      # 只有第一行 ModuleID 不同
grep -c alloca t1.ssa.optnone.ll             # 7
```

函数带着 `optnone` 属性时，mem2reg 直接跳过，不报错也不警告。

### mem2reg 能提升哪些 `alloca`

条件是这个栈槽的地址只被 `load` 和 `store` 直接使用。如果变量被取了地址并传给别的函数（地址「逃逸」了），编译器就无法确定它会在哪里被修改，只能留在内存里。

## 3. O2：完整优化之后

### 函数属性的变化

```llvm
; t1.ssa.ll
attributes #0 = { noinline nounwind uwtable ... }
; t1.O2.ll
attributes #0 = { mustprogress nofree noinline norecurse nosync nounwind willreturn memory(none) uwtable ... }
```

多出来的属性是优化器分析函数体之后**推导**出来的结论，供调用者做进一步优化：

| 属性 | 含义 |
| --- | --- |
| `memory(none)` | 不读也不写任何内存，是纯函数 |
| `willreturn` | 一定会返回，不会死循环 |
| `norecurse` | 不会递归调用自己 |
| `nofree` | 不会释放内存 |
| `nosync` | 不涉及线程同步操作 |
| `mustprogress` | 不会出现没有任何效果的无限循环 |

`noinline` 还在，它是 `-O0` 时 clang 加的，O2 不会主动去掉。

另外，定义行多了 `local_unnamed_addr`，表示这个函数的地址在本模块内不重要，链接器可以合并内容相同的函数。

### `add`

```llvm
%add = add nsw i32 %b, %a
```

只有操作数顺序从 `%a, %b` 变成了 `%b, %a`。加法满足交换律，优化器按内部的规范顺序重排了操作数，语义不变。这个函数在 mem2reg 之后已经没有可优化的了。

### `max`

```llvm
define dso_local noundef i32 @max(i32 noundef %a, i32 noundef %b) local_unnamed_addr #0 {
entry:
  %cond = tail call i32 @llvm.smax.i32(i32 %a, i32 %b)
  ret i32 %cond
}

declare i32 @llvm.smax.i32(i32, i32) #1
```

4 个基本块、1 个 `phi` 变成了一次调用。

- `@llvm.smax.i32` 是 LLVM 的**内建函数（intrinsic）**，表示有符号取最大值。名字以 `llvm.` 开头的都是 intrinsic，它们不是真正的函数调用，后端会直接翻译成对应的指令。
- 优化器认出了「比较后二选一」是取最大值的模式，换成了更高层的表达。这样后面的 pass 和后端一眼就知道这是 max，不用再从分支和 `phi` 里重新识别。
- 文件里多了一行 `declare`：用到的 intrinsic 需要声明。`declare` 没有函数体。
- 返回值上多了 `noundef`，也是推导出来的：两个参数都是 `noundef`，取最大值的结果自然也是。

### `sum`

```llvm
define dso_local i32 @sum(i32 noundef %n) local_unnamed_addr #0 {
entry:
  %cmp.not4 = icmp slt i32 %n, 1
  br i1 %cmp.not4, label %for.end, label %for.body.preheader

for.body.preheader:                               ; preds = %entry
  %0 = shl nuw i32 %n, 1
  %1 = add nsw i32 %n, -1
  %2 = zext nneg i32 %1 to i33
  %3 = add nsw i32 %n, -2
  %4 = zext i32 %3 to i33
  %5 = mul i33 %2, %4
  %6 = lshr i33 %5, 1
  %7 = trunc nuw i33 %6 to i32
  %8 = add i32 %0, %7
  %9 = add i32 %8, -1
  br label %for.end

for.end:                                          ; preds = %for.body.preheader, %entry
  %s.0.lcssa = phi i32 [ 0, %entry ], [ %9, %for.body.preheader ]
  ret i32 %s.0.lcssa
}
```

**循环消失了。** 没有任何往回跳的 `br`，文件末尾的循环元数据 `!5`、`!6` 也一并消失。

逐行翻译：

| IR | 含义 |
| --- | --- |
| `%cmp.not4 = icmp slt i32 %n, 1` | n < 1 ? |
| `br i1 %cmp.not4, label %for.end, ...` | 是则直接去 `for.end`，返回 0 |
| `%0 = shl nuw i32 %n, 1` | 2n（左移一位） |
| `%1 = add nsw i32 %n, -1` | n − 1 |
| `%2 = zext nneg i32 %1 to i33` | 把 n − 1 扩展到 33 位 |
| `%3 = add nsw i32 %n, -2` | n − 2 |
| `%4 = zext i32 %3 to i33` | 把 n − 2 扩展到 33 位 |
| `%5 = mul i33 %2, %4` | (n − 1)(n − 2) |
| `%6 = lshr i33 %5, 1` | 除以 2（逻辑右移一位） |
| `%7 = trunc nuw i33 %6 to i32` | 截回 32 位 |
| `%8 = add i32 %0, %7` | 2n + (n − 1)(n − 2)/2 |
| `%9 = add i32 %8, -1` | 再减 1 |

合起来：

```
sum(n) = 2n + (n-1)(n-2)/2 - 1
       = (4n + n² - 3n + 2 - 2) / 2
       = (n² + n) / 2
       = n(n+1)/2
```

优化器把循环换成了等差数列求和公式，只是写法和课本上的不一样。验算：n = 4 时，8 + 3 − 1 = 10，等于 1+2+3+4。

几个细节：

- **`i33` 是 33 位整数。** LLVM IR 的整数可以是任意位宽。乘积要先除以 2 再截成 32 位，为了让最终的 32 位结果正确，乘积本身需要保留 33 位。
- **新出现的标记**，和 `nsw` 是同一类东西，都是给优化器的承诺：
  - `shl nuw`：左移不会把非零位移出去
  - `zext nneg`：被扩展的数是非负的
  - `trunc nuw`：被截掉的高位都是 0
- **`for.end` 的 `phi`**：从 `entry` 直接来（n < 1）取 0，从计算块来取 `%9`。
- **块名和值名是优化过程留下的痕迹。** `for.body.preheader` 原本是循环的前置块，`lcssa` 是 loop-closed SSA 的缩写。循环已经没了，名字还留着。

## 4. llc：从 IR 到 x86-64 汇编

### 读汇编前要知道的

- 语法是 AT&T 格式：源操作数在前，目的操作数在后；寄存器带 `%` 前缀。
- 调用约定是 System V AMD64：第一个整数参数在 `edi`，第二个在 `esi`，返回值在 `eax`。
- 点号开头的是伪指令，不是机器指令：

| 伪指令 | 作用 |
| --- | --- |
| `.text` | 以下内容放进代码段 |
| `.globl add` | 符号 `add` 对外可见 |
| `.type add,@function`、`.size` | 符号的类型和大小 |
| `.cfi_*` | 栈展开信息，供调试器和异常处理使用。来自函数属性 `uwtable` |
| `.ident` | 编译器标识，对应 IR 里的 `!llvm.ident` |
| `.section ".note.GNU-stack"` | 声明这个目标文件不需要可执行的栈 |

- `# kill: def $esi killed $esi def $rsi` 是后端打印的寄存器活跃性注释，不是指令。
- 每个函数开头的 `pushq %rbp`、`movq %rsp, %rbp` 和结尾的 `popq %rbp` 是在维护帧指针，来自函数属性 `"frame-pointer"="all"`。

下面的汇编都去掉了伪指令和帧指针操作。

### `add`

```asm
add:
        leal    (%rdi,%rsi), %eax      # eax = rdi + rsi
        retq
```

`lea` 本来是算地址的指令，这里被用来做加法：一条指令完成「相加并把结果放进第三个寄存器」，不破坏两个源操作数。

### `max`

```asm
max:
        movl    %esi, %eax             # eax = b
        cmpl    %esi, %edi             # 比较 a 和 b
        cmovgl  %edi, %eax             # 如果 a > b，eax = a
        retq
```

`llvm.smax` 变成了 `cmp` 加 `cmov`（条件传送）。全程没有跳转指令，CPU 不需要做分支预测。

从 C 的三目运算符，到 IR 的分支加 `phi`，到 `llvm.smax`，最后落成一条 `cmov`。

### `sum`

```asm
sum:
        testl   %edi, %edi             # 检查 n
        jle     .LBB2_1                # n <= 0 则跳到返回 0 的分支
        leal    -1(%rdi), %eax         # eax = n - 1
        leal    -2(%rdi), %ecx         # ecx = n - 2
        imulq   %rax, %rcx             # rcx = (n-1)(n-2)，64 位乘法
        shrq    %rcx                   # rcx /= 2
        leal    (%rcx,%rdi,2), %eax    # eax = rcx + 2n
        decl    %eax                   # eax -= 1
        retq
.LBB2_1:
        xorl    %eax, %eax             # eax = 0
        retq
```

IR 和汇编的对应关系：

| IR | 汇编 | 说明 |
| --- | --- | --- |
| `icmp slt i32 %n, 1` 加 `br` | `testl` 加 `jle` | n < 1 和 n <= 0 等价 |
| `add nsw i32 %n, -1` | `leal -1(%rdi), %eax` | |
| `add nsw i32 %n, -2` | `leal -2(%rdi), %ecx` | |
| 两条 `zext ... to i33` | 没有对应指令 | 写 32 位寄存器会自动把高 32 位清零，扩展是免费的 |
| `mul i33` | `imulq` | x86 没有 33 位寄存器，用 64 位的 |
| `lshr i33 %5, 1` | `shrq %rcx` | |
| `trunc ... to i32` | 没有对应指令 | 直接用寄存器的低 32 位 |
| `shl nuw i32 %n, 1` 和 `add i32 %0, %7` | `leal (%rcx,%rdi,2), %eax` | 两条 IR 指令合并成一条 `lea` |
| `add i32 %8, -1` | `decl %eax` | |
| `phi i32 [ 0, ... ], [ %9, ... ]` | 两条返回路径各自给 `eax` 赋值 | |

三个现象值得记住：

- **IR 指令和机器指令不是一一对应的。** 有的 IR 指令不产生任何机器码（`zext`、`trunc`），有的多条合并成一条（`shl` 加 `add` 变成带比例因子的 `lea`）。这个匹配过程叫指令选择。
- **`i33` 这种非标准位宽在后端被放进了 64 位寄存器。** 这个过程叫类型合法化。
- **`phi` 没有对应的指令。** 后端的做法是让两条路径各自把结果放进同一个寄存器 `eax`，这里还顺便把返回指令复制了一份，省掉一次跳转。

## 5. 三个阶段的分工

| 阶段 | 工具 | 做了什么 | 不做什么 |
| --- | --- | --- | --- |
| 前端 | clang | 把 C 翻译成 IR，变量全部放栈上 | 不构造 SSA，不优化 |
| 中端 | opt | 与目标机器无关的优化：建 SSA、识别模式、消除循环、推导属性 | 不关心寄存器和具体指令 |
| 后端 | llc | 指令选择、类型合法化、寄存器分配、生成汇编 | 不再做高层的变换 |

前端故意生成笨拙但绝对正确的代码，把优化集中交给中端。这样任何语言的前端都不需要自己实现优化，任何目标机器的后端都能享受到同一套优化。

## 6. 还没弄清的问题

1. 是 O2 管线里的哪一个 pass 把 `sum` 的循环变成了公式？它依据什么判断可以这样做？
2. `max` 的分支和 `phi` 是在哪一步变成 `llvm.smax` 的？
3. `add` 的操作数顺序是哪个 pass 调换的？

三个问题可以用同一个办法查：

```bash
opt -passes='default<O2>' -print-changed -disable-output t1.O0.ll 2>&1 | less
```