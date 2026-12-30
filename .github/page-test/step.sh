#!/bin/bash
# step.sh <name> <command...>: runs a command and shows the important lines of its output on the page of the run
name=$1; shift
log=$RUNNER_TEMP/$name.log
"$@" 2>&1 | tee "$log"
code=${PIPESTATUS[0]}
show() { head -c 6000 | sed 's/%/%25/g' | tr -d '\r' | sed ':a;N;$!ba;s/\n/%0A/g'; }
if [ "$code" != 0 ]; then
    text=$({ grep -aE '(error|Error|ERROR)[: ]|undefined reference|No rule|not found' "$log" | head -n 15; echo "--- end of the log"; tail -n 25 "$log"; } | cut -c1-300 | show)
    echo "::error title=$name failed ($code)::$text"
elif [ "$name" = page ]; then
    echo "::notice title=page::$(tail -n 40 "$log" | cut -c1-300 | show)"
fi
exit "$code"
