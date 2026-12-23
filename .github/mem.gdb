set pagination off
set confirm off
handle SIGPWR SIGXCPU SIGPIPE nostop noprint pass
break GC_malloc
commands
silent
printf "A GC_malloc %lu\n", $rdi
bt 9
continue
end
break GC_malloc_atomic
commands
silent
printf "A GC_malloc_atomic %lu\n", $rdi
bt 9
continue
end
break GC_realloc
commands
silent
printf "A GC_realloc %lu\n", $rsi
bt 9
continue
end
echo READY\n
continue
