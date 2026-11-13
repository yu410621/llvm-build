target triple = "x86_64-unknown-linux-gnu"

define i32 @mysum(i32 %n) {
entry:
    br label %loop

loop:
    %s = phi i32 [ 0, %entry ], [ %s.next, %body ]
    %i = phi i32 [ 1, %entry ], [ %i.next, %body ]  
    %cond = icmp sle i32 %i, %n
    br i1 %cond, label %body, label %exit

body:
    %s.next = add nsw i32 %s, %i
    %i.next = add nsw i32 %i, 1
    br label %loop

exit:
    ret i32 %s
}
