target triple = "x86_64-unknown-linux-gnu"

define i32 @myfact(i32 %n) {
entry:
    br label %loop

loop:
    %acc = phi i32 [ 1, %entry ], [ %acc.next, %body ]
    %i = phi i32 [ 2, %entry ], [ %i.next, %body ]
    %cond = icmp sle i32 %i, %n
    br i1 %cond, label %body, label %exit

body:
    %acc.next = mul nsw i32 %acc, %i
    %i.next = add nsw i32 %i, 1
    br label %loop

exit:
    ret i32 %acc
}
