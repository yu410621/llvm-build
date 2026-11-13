target triple = "x86_64-unknown-linux-gnu"

define i32 @mygcd(i32 %a, i32 %b) {
entry:
    br label %loop

loop:
    %b.val = phi i32 [ %b, %entry ], [ %t, %body ]
    %a.val = phi i32 [ %a, %entry ], [ %b.val, %body ]
    %cond = icmp eq i32 %b.val, 0
    br i1 %cond, label %exit, label %body

body:
    %t = srem i32 %a.val, %b.val
    br label %loop


exit:
    
    ret i32 %a.val
}
