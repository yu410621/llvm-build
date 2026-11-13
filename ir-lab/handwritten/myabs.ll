target triple = "x86_64-unknown-linux-gnu"

define i32 @myabs(i32 %x) {
entry:
    %isneg = icmp slt i32 %x, 0
    br i1 %isneg, label %neg, label %done

neg:
    %negx = sub nsw i32 0, %x 
    br label %done

done:
    %r = phi i32 [%x, %entry], [%negx, %neg]
    ret i32 %r
}
