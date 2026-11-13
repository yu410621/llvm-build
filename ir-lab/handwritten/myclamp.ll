target triple = "x86_64-unknown-linux-gnu"

define i32 @myclamp(i32 %n, i32 %min, i32 %max) {
entry:
    %cond1 = icmp slt i32 %n, %min
    br i1 %cond1, label %return_min, label %check_max

return_min:
    br label %exit

check_max:
    %cond2 = icmp sgt i32 %n, %max
    br i1 %cond2, label %return_max, label %exit

return_max:
    br label %exit

exit:
    %ret = phi i32 [ %min, %return_min ], [ %max, %return_max ], [ %n, %check_max ]
    ret i32 %ret
}
