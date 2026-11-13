# 手写 IR 与 pass 调试：命令速查和要点

调试 IR 和追踪 pass 时用到的命令。

- 代码：`ir-lab/handwritten/` 下的 `myabs.ll`、`mysum.ll`、`myfact.ll`、`myclamp.ll`、`mygcd.ll` 和 `main.c`
- 相关笔记：[ll-file-basics.md](ll-file-basics.md)、[ir-from-O0-to-asm.md](ir-from-O0-to-asm.md)
- 环境：自行构建的 LLVM 23.1.5（Release + assertions）


## 1. 命令速查

### 1.1 从 C 生成 IR

| 命令 | 用途 |
| --- | --- |
| `clang -O0 -Xclang -disable-O0-optnone -S -emit-llvm f.c -o f.ll` | 生成未优化的文本 IR，且允许后续 pass 处理 |
| `clang -O2 -S -emit-llvm f.c -o f.ll` | 直接看 O2 的结果 |
| `clang -c -emit-llvm f.c -o f.bc` | 生成 bitcode |

不加 `-Xclang -disable-O0-optnone` 时函数带 `optnone` 属性，所有优化 pass 都会跳过它，而且不报错。

### 1.2 校验和运行手写的 IR

| 命令 | 用途 |
| --- | --- |
| `opt -passes=verify -disable-output f.ll` | 校验 IR 是否合法。没有输出即通过 |
| `for f in my*.ll; do opt -passes=verify -disable-output "$f" && echo "$f ok"; done` | 批量校验 |
| `clang main.c myabs.ll mysum.ll -o test && ./test` | 把 `.c` 和 `.ll` 一起编译链接后运行，验证逻辑 |

- `-disable-output`：不写出结果文件，只要副作用（校验、打印）。
- 手写文件第一行加 `target triple = "x86_64-unknown-linux-gnu"`，否则 clang 链接时会有 `overriding the module target triple` 警告。
- verify 只保证结构合法，不保证算得对。每个函数至少测正常值、边界值、能走到每条分支的值。

### 1.3 查看 IR 的结构

这些都是把分析 pass 的结果打印出来，不修改 IR。

| 命令 | 输出 |
| --- | --- |
| `opt -passes=dot-cfg -disable-output f.ll` | 控制流图，写到隐藏文件 `.<函数名>.dot` |
| `opt -passes=dot-cfg-only -disable-output f.ll` | 同上，但块里只显示名字不显示指令 |
| `opt -passes=dot-dom -disable-output f.ll` | 支配树，写到 `dom.<函数名>.dot` |
| `dot -Tpng .mysum.dot -o mysum-cfg.png` | 把 `.dot` 渲染成图片（需要 graphviz） |
| `opt -passes='print<domtree>' -disable-output f.ll` | 文本形式的支配树 |
| `opt -passes='print<domfrontier>' -disable-output f.ll` | 每个块的支配边界 |
| `opt -passes='print<loops>' -disable-output f.ll` | 循环及其 header、latch、exiting 块 |
| `opt -passes='print<scalar-evolution>' -disable-output f.ll` | 每个值的递推公式和循环执行次数 |

- `print<...>` 必须加单引号，否则 shell 会把 `<` `>` 当成重定向。
- `print<domtree>` 输出里花括号中的大数是未计算的内部编号，忽略；缩进表示树的层级。

### 1.4 运行 pass

| 命令 | 用途 |
| --- | --- |
| `opt -print-passes \| less` | 列出所有可用的 pass 名字 |
| `opt -passes=mem2reg -S f.ll -o out.ll` | 跑单个 pass |
| `opt -passes=mem2reg,simplifycfg,instcombine -S f.ll` | 自己拼管线，按从左到右的顺序执行 |
| `opt -passes='default<O2>' -S f.ll` | 跑标准 O2 管线。同类还有 `O1`、`O3`、`Os`、`Oz` |
| `opt -passes='indvars,loop-deletion' -S mysum.ll` | 只用两个 pass 就能把 `mysum` 的循环变成公式 |
| `opt -passes=instnamer -S f.ll` | 给没有名字的值和块起名，便于阅读全是数字编号的 IR |

- `-S`：输出文本 IR。不加则输出 bitcode。
- 不加 `-o` 时结果打印到标准输出。

### 1.5 追踪 pass 做了什么

这一组是调试优化问题的主力。

| 命令 | 用途 |
| --- | --- |
| `opt -passes='default<O2>' -debug-pass-manager -disable-output f.ll` | 打印管线里实际执行的每个 pass 和分析 |
| `opt -passes='default<O2>' -print-changed -disable-output f.ll` | 每个 pass 之后打印 IR，未改动的标记为 omitted |
| `opt -passes='default<O2>' -print-changed=quiet -disable-output f.ll` | 只打印真正改动了 IR 的 pass |
| `opt -passes='default<O2>' -print-changed=diff -disable-output f.ll` | 以 diff 形式显示每个 pass 的改动 |
| `opt -passes='default<O2>' -print-after=instcombine -disable-output f.ll` | 只在指定 pass 之后打印 IR |
| `opt -passes='default<O2>' -print-before=instcombine -disable-output f.ll` | 只在指定 pass 之前打印 IR |
| `-filter-print-funcs=sum` | 配合上面任何一个打印选项，只看一个函数 |

最常用的两条组合：

```bash
# 列出改动过某个函数的所有 pass
opt -passes='default<O2>' -print-changed=quiet -filter-print-funcs=sum \
    -disable-output t1.O0.ll 2>&1 | grep '^\*\*\*'

# 逐段看每次改动后的 IR
opt -passes='default<O2>' -print-changed=quiet -filter-print-funcs=sum \
    -disable-output t1.O0.ll 2>&1 | less
```

- 这些调试输出走标准错误，接管道或重定向时必须加 `2>&1`。
- `-debug-pass-manager` 输出的三种行：`Running pass:` 是变换，`Running analysis:` 是分析，`Invalidating analysis:` 是分析结果因 IR 改动而作废。
- `-debug-pass-manager` 里的名字是 C++ 类名，和 `-passes=` 用的名字不同。常见对应：

| `-passes=` 里的名字 | 输出里的类名 |
| --- | --- |
| `mem2reg` | `PromotePass` |
| `sroa` | `SROAPass` |
| `instcombine` | `InstCombinePass` |
| `simplifycfg` | `SimplifyCFGPass` |
| `indvars` | `IndVarSimplifyPass` |
| `loop-deletion` | `LoopDeletionPass` |
| `loop-rotate` | `LoopRotatePass` |



| 命令 | 用途 |
| --- | --- |
| `opt -passes=instcombine -debug-only=instcombine -disable-output f.ll` | 打印某个 pass 内部的调试日志 |
| `opt -passes='default<O2>' -stats -disable-output f.ll` | 打印各 pass 的统计数字，例如删除了多少条指令 |

### 1.6 后端与格式转换

| 命令 | 用途 |
| --- | --- |
| `llc f.ll -o f.s` | IR 编译成本机汇编 |
| `llvm-as f.ll -o f.bc` | 文本 IR 转 bitcode |
| `llvm-dis f.bc -o f.ll` | bitcode 转文本 IR |

### 1.7 配合使用的 shell 小技巧

| 命令 | 用途 |
| --- | --- |
| `opt ... -S f.ll \| sed -n '/^define.*@max/,/^}/p'` | 从输出里只截取一个函数 |
| `opt -passes=mem2reg -S f.ll \| grep -c alloca` | 数还剩多少个 `alloca`，判断 pass 是否生效 |
| `diff a.ll b.ll` | 对比两个阶段的 IR |
| `ls -a` | `dot-cfg` 生成的是隐藏文件，要加 `-a` 才看得到 |

## 2. 三类问题的排查流程

### IR 不合法

1. 跑 `opt -passes=verify -disable-output f.ll`。
2. 看报错的形式。带行号和 `^` 的是解析错误，属于语法或类型问题；以 `input module is broken!` 结尾的是校验错误，违反了结构规则。
3. 对照第 5 节的报错表。

### 某个优化是哪个 pass 做的

1. 用 `-print-changed=quiet -filter-print-funcs=<函数>` 加 `grep '^\*\*\*'`，列出改动过它的 pass。
2. 去掉 `grep`，从上往下看，盯住关心的那条指令或那个结构。
3. 它第一次消失或变形的那一段，上方的标题就是答案。
4. 用 `-passes=` 只跑相关的几个 pass 来复现，确认结论。

### 某个优化为什么没发生

1. 函数是否带 `optnone`？看文件末尾的 `attributes`。
2. 管线里有没有跑那个 pass？用 `-debug-pass-manager` 加 `grep` 确认。
3. 进入那个 pass 之前，IR 是不是它能识别的形态？用 `-print-before=<pass>` 查看。很多优化依赖前面的 pass 先做整理。
4. 单独用 `-passes=<pass>` 跑一遍，排除管线顺序的影响。

## 3. 手写 IR 的规则

最小模板：

```llvm
define i32 @add(i32 %a, i32 %b) {
entry:
  %sum = add i32 %a, %b
  ret i32 %sum
}
```

文件头、`dso_local`、`noundef`、`align`、属性组、元数据都可以省。

四条容易卡住的规则：

1. **没有赋值语句。** 不能写 `%y = %x`。名字是值的标签，不是存储单元。C 里的 `a = b` 不生成任何指令，后面要用新的 `a` 时直接写 `b` 对应的名字。
2. **每个名字只能定义一次。** `s = s + i` 要写成 `%s.next = add i32 %s, %i`。
3. **没有取负和取反指令。** 取负是 `sub i32 0, %x`，按位取反是 `xor i32 %x, -1`。
4. **入口块不能有前驱。** 循环头必须是单独的块，入口块里只写一条 `br`。

四步写法：

1. 画控制流图，把代码切成基本块。
2. 找汇合点：有两条以上入边的块。对每个汇合点，哪些变量在不同来路上的值不同，就各需要一个 `phi`。
3. 给每个值起名字。一个 C 变量每被赋值一次，就是一个新的 SSA 名字。
4. 逐块写指令，每个块以终结指令结尾，写完就校验。

## 4. 五个函数

| 文件 | 基本块 | `phi` | 要点 |
| --- | --- | --- | --- |
| `myabs.ll` | `entry`、`neg`、`done` | `done` 里 1 个 | 最简单的分支汇合 |
| `mysum.ll` | `entry`、`loop`、`body`、`exit` | `loop` 里 2 个 | 循环里改了几个变量，循环头就有几个 `phi` |
| `myfact.ll` | 同上 | `loop` 里 2 个 | 结构和 `mysum` 相同 |
| `myclamp.ll` | `entry`、`return_min`、`check_max`、`return_max`、`exit` | `exit` 里 1 个，3 项 | `phi` 的项数等于前驱数 |
| `mygcd.ll` | `entry`、`loop`、`body`、`exit` | `loop` 里 2 个 | 一个 `phi` 引用同块的另一个 `phi` |

三个细节：

- **`mysum` 在 `exit` 返回 `%s` 而不是 `%s.next`。** 退出循环是在 `loop` 块判断条件为假时发生的，那一刻的累加值是 `%s`。`%s.next` 定义在 `body`，而 `body` 不支配 `exit`，用它会被 verify 拒绝。
- **`myclamp` 的 `return_max` 不能省，`return_min` 可以省。** `check_max` 有两条路到 `exit` 且带不同的值，`phi` 按来源块区分，必须有一个中转块。`entry` 到 `exit` 只有一条路，可以直接跳，`phi` 里写 `[ %min, %entry ]`。
- **`mygcd` 的 `%a.val = phi i32 [ %a, %entry ], [ %b.val, %body ]`。** 同一个块里的所有 `phi` 是同时取值的，所以这里读到的是上一轮的 `%b.val`，对应 C 代码的 `a = b`。最初的错误写法是 `%a_new = %b.val`，违反规则 1。

## 5. 报错对照表

解析错误（带行号和 `^`）：

| 错误信息 | 原因 | 改法 |
| --- | --- | --- |
| `expected instruction opcode`，`^` 指向标号 | 上一个基本块漏了终结指令 | 补上 `br` 或 `ret` |
| `expected instruction opcode`，`^` 指向 `=` 后面的值 | 写了 `%y = %x` | 删掉这行，直接用 `%x` |
| `multiple definition of local value named 's'` | 同一个名字定义了两次 | 换一个新名字 |
| `'%y' defined with type 'i64' but expected 'i32'` | 操作数类型不一致 | 统一类型或先做转换 |

校验错误（以 `input module is broken!` 结尾）：

| 错误信息 | 原因 | 改法 |
| --- | --- | --- |
| `Instruction does not dominate all uses!` | 用了一个在某些路径上还没算出来的值 | 通常是漏了 `phi`，或 `phi` 的值和来源块配反了 |
| `PHINode should have one entry for each predecessor of its parent basic block!` | `phi` 的项数和前驱数不一致 | 数清有哪些块能跳到这里 |
| `PHI nodes not grouped at top of basic block!` | `phi` 前面有别的指令 | 把 `phi` 挪到块的最前面 |
| `Entry block to function must not have predecessors!` | 有跳转指回入口块 | 把循环头拆成单独的块 |

## 6. 概念

### 支配

| 术语 | 定义 |
| --- | --- |
| A 支配 B | 从入口到 B 的每条路径都经过 A。每个块支配自己 |
| A 严格支配 B | A 支配 B，且 A 不是 B |
| 直接支配者 | 严格支配 B 的块里离 B 最近的那个 |
| 支配树 | 每个块挂在它的直接支配者下面。A 支配 B 等价于 A 是 B 在树上的祖先或 B 自己 |

判断支配只看一件事：有没有绕开它的路径。写在前面、画在上面都不等于支配。

SSA 的合法性规则：**值的定义必须支配它的每一处使用。** `phi` 是特例：每一项只要求定义支配对应前驱块的末尾。

### 支配边界与 `phi` 的位置

**Y 属于 X 的支配边界：X 支配 Y 的某个前驱，但 X 不严格支配 Y。**

直观理解：变量在 X 里被赋值后，在 X 支配的范围内这个值是确定的。走出这个范围踏进的第一个块，还有别的路能到达，别的路带来的是另一个值，两个值在这里相遇。

放 `phi` 的三步：

1. 对每个变量，列出给它赋值的块。参数和初值算在 `entry`。
2. 对每个这样的块 X，在 X 的支配边界的每个块里给这个变量放一个 `phi`。
3. 新放的 `phi` 也是一次赋值，对它所在的块重复第 2 步，直到不再增加。

五个函数的验证（`print<domfrontier>` 的结果）：

| 函数 | 变量在哪些块被赋值 | 这些块的支配边界 | `phi` 的位置 |
| --- | --- | --- | --- |
| `myabs` | `entry`、`neg` | `neg` 的是 `done` | `done` |
| `mysum`、`myfact`、`mygcd` | `entry`、`body` | `body` 的是 `loop` | `loop` |
| `myclamp` | `return_min`、`check_max`、`return_max` | 三个都是 `exit` | `exit` |

`loop` 的支配边界是它自己：`loop` 支配 `body`，`body` 是 `loop` 的前驱，而一个块不严格支配自己。

两条经验规则，是支配边界在规整结构上的结果：

- `if` 的分支里改了变量，`phi` 在分支汇合的块。
- 循环体里改了变量，`phi` 在循环头。

嵌套时要用到第 3 步。循环里的 `if` 分支中修改变量，需要两个 `phi`：一个在 `if` 的汇合块，一个在循环头。

不确定时的核对办法：把逻辑写成 C，用 `clang -O0` 加 `opt -passes=mem2reg` 生成，和自己的预测比较。

### 循环术语

回边：一条边 A → B，如果 B 支配 A，它就是回边。

| 术语 | 含义 | `mysum` 中 |
| --- | --- | --- |
| header | 回边指向的块，循环的唯一入口 | `loop` |
| latch | 回边的起点 | `body` |
| preheader | 循环外唯一跳向 header 的块 | `entry` |
| exiting block | 循环内能跳到循环外的块 | `loop` |
| exit block | 循环外接收跳出的块 | `exit` |

### 分析 pass 和变换 pass

分析 pass 只计算信息（支配树、循环信息、标量演化），变换 pass 修改 IR。变换依赖分析的结果。变换改动 IR 之后，受影响的分析结果作废，下次使用时重新计算。

## 7. 两个追踪案例

### `max` 怎么变成 `llvm.smax`

三个 pass 接力：

| 步骤 | pass | 变化 |
| --- | --- | --- |
| 1 | SimplifyCFG | 分支加 `phi` 折叠成一条 `select`，四个块变一个 |
| 2 | SROA | 消除 `alloca`、`store`、`load` |
| 3 | InstCombine | 「比较后选较大的」识别成 `llvm.smax` |

只跑 `mem2reg,simplifycfg,instcombine` 三个 pass 就能复现。

结论：

- O2 管线里消除栈槽的是 SROA，不是 mem2reg。SROA 还能把结构体和数组拆成标量再提升。
- 优化是接力完成的。InstCombine 不认识分支加 `phi` 的形态，要等 SimplifyCFG 先变成 `select`。
- `select i1 %c, i32 %a, i32 %b`：条件为真取 `%a`，否则取 `%b`，是不带跳转的二选一。

### `sum` 的循环怎么变成公式

答案是 IndVarSimplify，之后由 LoopDeletion 删除空循环。

- IndVarSimplify 依赖 ScalarEvolution（标量演化）分析。这个分析能识别循环里按固定规律变化的值，并推导出循环结束时的值。
- 既然能直接算出最终值，循环外对 `s` 的使用就被替换成公式。循环里算的东西没人用了，LoopDeletion 把它删掉。

用 `print<scalar-evolution>` 可以直接看到这个分析的结论。对 `mysum.ll` 的输出节选：

```
%i = phi i32 [ 1, %entry ], [ %i.next, %body ]
-->  {1,+,1}<nuw><nsw><%loop>
%s = phi i32 [ 0, %entry ], [ %s.next, %body ]
-->  {0,+,1,+,1}<%loop>
Loop %loop: backedge-taken count is (0 smax %n)
```

- `{1,+,1}`：初值 1，每轮加 1。这就是归纳变量。
- `{0,+,1,+,1}`：初值 0，每轮加的量本身也在每轮加 1。即二阶递推，对应求和。
- `backedge-taken count is (0 smax %n)`：回边执行的次数是 n 和 0 中较大的那个，也就是循环执行 n 次。

`nsw` 在这里起了作用：有了「`i` 自增不会溢出」的保证，才能确定循环执行次数。

用手写的 `mysum.ll` 复现，只需要两个 pass：

```bash
opt -passes='indvars,loop-deletion' -S mysum.ll
```

对比：`myfact` 在 O2 之后循环还在。累加有闭式公式，累乘没有。
