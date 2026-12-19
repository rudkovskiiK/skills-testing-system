#!/bin/bash
# runtest.sh - this file is part of skills-testing-system
# Copyright (C) 2026  Kirill Rudkovskii
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

serverPid=-1

quit() {
    local exitStatus="$1"
    if [ "$serverPid" -ne -1 ]; then
        kill "$serverPid"
    fi
    if [ "$exitStatus" -eq 0 ]; then
        echo -ne "\r$(echo "$prompt" | sed 's/./ /g')"
        echo -e '\r\033[32m<< bye! >>\033[0m'
    fi
    exit "$exitStatus"
}
trap 'quit 0' SIGTERM SIGINT SIGQUIT

echoYellow() {
    echo -e "\033[33m$1\033[0m"
}

error() {
    echoYellow "$1"
    quit 1
}

if [ $# -ne 1 ]; then
    error "Error! Use: runtest test_dir_name"
fi

testDir="${1%/}"
if [ ! -d "$testDir" ]; then
    error "Error: directory \"$testDir\" doesn't exist!"
fi
if ! ls "$testDir/"{pyenv,conf.txt,lib,data,run-stud-code.sh,work-tmp,test.db,log.txt} &> /dev/null; then
    error "Error: directory \"$testDir\" isn't correct!"
fi

if [ -z "$STS_SERVER_PATH" ]; then
    error "Error: global variable \"STS_SERVER_PATH\" is not defined!"
fi

dbFile="$testDir/test.db"
confFile="$testDir/conf.txt"
logFile="$testDir/log.txt"
logNumLine="$(cat "$logFile" | wc -l)"

getPropertyFromConfig() {
    local propName="$1"
    local templateValue="$2"
    local s='[[:space:]]'
    local propValue="$(sed -n "s/$s//g ; s/^$propName://p" < "$confFile")"
    if [ -z "$propValue" ]; then
        echo "Error: property \"${propName}\" is incorrect or missing in configuration file!"
        return 1
    fi
    if [ "$(echo "$propValue" | wc -l)" -gt 1 ]; then
        echo "Error: property \"${propName}\" is duplicated in configuration file!"
        return 2
    fi
    if ! echo "$propValue" | grep -P "^($templateValue)$" &> /dev/null; then
        echo "Error: the value of property \"$propName\" doesn't match the pattern \"$templateValue\" in configuration file!"
        return 3
    fi
    echo "$propValue" | tr -d '\n'
    return 0
}

readConfig() {
    local answer=""
    answer="$(getPropertyFromConfig "timeout" "\d+")"
    test $? -eq 0 && export STS_TIMEOUT="$answer" || error "$answer"

    answer="$(getPropertyFromConfig "nice" "[0-9]|1[0-9]")"
    test $? -eq 0 && export STS_NICE="$answer" || error "$answer"

    answer="$(getPropertyFromConfig "MemoryHigh" "\d+[KMGT%]?|infinity")"
    test $? -eq 0 && export STS_MEMORY_HIGH="$answer" || error "$answer"

    answer="$(getPropertyFromConfig "MemoryMax" "\d+[KMGT%]?|infinity")"
    test $? -eq 0 && export STS_MEMORY_MAX="$answer" || error "$answer"

    answer="$(getPropertyFromConfig "MemorySwapMax" "\d+[KMGT]?|infinity")"
    test $? -eq 0 && export STS_MEMORY_SWAP_MAX="$answer" || error "$answer"

    answer="$(getPropertyFromConfig "RunTasksMax" "\d+")"
    test $? -eq 0 && export STS_RUN_TASKS_MAX="$answer" || error "$answer"

    answer="$(getPropertyFromConfig "StudProcMax" "\d+")"
    test $? -eq 0 && export STS_STUD_PROC_MAX="$answer" || error "$answer"
}
readConfig
chmod -R 755 "$testDir/work-tmp/"* 2> /dev/null
rm -rf "$testDir/work-tmp/"*
mkdir "$testDir/work-tmp/code"
mkdir "$testDir/work-tmp/out"
mkdir "$testDir/work-tmp/msg"
mkdir "$testDir/work-tmp/stud-home"

checkCmd() {
    local line="$1"
    local template="$2"
    echo "$line" | grep -P "$template" &> /dev/null
    return $?
}

getStudentResult() {
    local studentId="$1"
    local allTasks=($(echo "SELECT task_id FROM students_tasks WHERE student_id = $studentId" | sqlite3 "$dbFile"))
    local solvedTasks=($(echo "SELECT task_id FROM results WHERE student_id = $studentId AND status = 1" | sqlite3 "$dbFile"))
    local result=$(echo "(${#solvedTasks[*]}/${#allTasks[*]})*100" | bc -l)
    printf "%.2f" $result
}

indent() {
    sed 's/^/ /'
}

printStudents() {
    local students=""
    if [ $# -eq 2 ]; then
        local nGroups="$1"
        local groupIds="$2"
        local nGroupsFound="$(echo "SELECT COUNT(*) FROM groups WHERE id IN ($groupIds)" | sqlite3 "$dbFile")"
        if [ "$nGroupsFound" -ne "$nGroups" ]; then
             echoYellow "Error: incorrect group id(s)!"
             return 1
        else
            students="$(echo "SELECT s.id, s.full_name, s.login_permission, g.name\
                       FROM students AS s JOIN groups AS g ON s.group_id = g.id\
                       WHERE s.group_id IN ($groupIds)\
                       ORDER BY s.full_name" | sqlite3 "$dbFile")"
        fi
    else
        students="$(echo "SELECT s.id, s.full_name, s.login_permission, g.name\
                   FROM students AS s JOIN groups AS g ON s.group_id = g.id\
                   ORDER BY s.full_name" | sqlite3 "$dbFile")"
    fi
    local out='id|fullName|res(%)|lp|group'
    while read studLine; do
        local studentId="$(echo "$studLine" | cut -d '|' -f 1)"
        local fullName="$(echo "$studLine" | cut -d '|' -f 2)"
        local loginPermission="$(echo "$studLine" | cut -d '|' -f 3)"
        if [ "$loginPermission" -eq 1 ]; then
            loginPermission="\033[32mt\033[0m"
        else
            loginPermission="\033[31mf\033[0m"
        fi
        local group="$(echo "$studLine" | cut -d '|' -f 4)"
        local result="$(getStudentResult "$studentId")"
        out+="\n$studentId|$fullName|$result|$loginPermission|$group"
    done <<< "$students"
    echo -e "$out" | column -t -s '|' -o ' | '
    return 0
}

printNoResultReason() {
    local studentId="$1"
    local taskId="$2"
    local query="SELECT id FROM students WHERE id = $studentId"
    if [ -z "$(echo "$query" | sqlite3 "$dbFile")" ]; then
        echoYellow "Error: no such student with id = $studentId!"
        return 1
    fi
    query="SELECT id FROM tasks WHERE id = $taskId"
    if [ -z "$(echo "$query" | sqlite3 "$dbFile")" ]; then
        echoYellow "Error: no such task with id = $taskId!"
        return 2
    fi
    query="SELECT * FROM students_tasks WHERE student_id = $studentId AND task_id = $taskId"
    if [ -z "$(echo "$query" | sqlite3 "$dbFile")" ]; then
        echoYellow "Error: Task with id = $taskId is not assigned to student with id = $studentId"
        return 3
    fi
    echoYellow "Error: student with id = $studentId has not yet started solving task with id = $taskId!"
    return 4
}

prompt="\033[32m($testDir)>> \033[0m"
echo -en "$prompt"
while read line; do
    line="$(echo "$line" | sed -E 's/[[:space:]]{2,}/ /g ; s/^ | $//g')"
    nArgs="$(echo "$line" | wc -w)"
    if checkCmd "$line" '^g$'; then
        echo 'SELECT id, name FROM groups' | sqlite3 -header "$dbFile" | column -t -s '|' -o ' | ' | indent
    elif checkCmd "$line" '^s$'; then
        printStudents | indent
    elif checkCmd "$line" '^s csv$'; then
        printStudents | sed 's/[[:space:]]*|[[:space:]]*/,/g'
    elif checkCmd "$line" '^sg( \d+)+$'; then
        groupIds="$(echo "$line" | cut -d ' ' -f 2- | tr ' ' ',')"
        printStudents "$(( nArgs - 1 ))" "$groupIds" | indent
    elif checkCmd "$line" '^sg (\d+ )+csv$'; then
        groupIds="$(echo "$line" | cut -d ' ' -f 2-"$(( nArgs - 1 ))" | tr ' ' ',')"
        printStudents "$(( nArgs - 2 ))" "$groupIds" | sed 's/[[:space:]]*|[[:space:]]*/,/g'
    elif checkCmd "$line" '^lp [tf]$'; then
        flag="$(echo "$line" | cut -d ' ' -f 2 | tr 't' '1' | tr 'f' '0')"
        echo "UPDATE students SET login_permission = $flag" | sqlite3 "$dbFile"
    elif checkCmd "$line" '^lps (\d+ )+[tf]$'; then
        studentIds="$(echo "$line" | cut -d ' ' -f 2-"$(( nArgs - 1 ))" | tr ' ' ',')"
        flag="$(echo "$line" | cut -d ' ' -f "$nArgs" | tr 't' '1' | tr 'f' '0')"
        nStudFound="$(echo "SELECT COUNT(*) FROM students WHERE id IN ($studentIds)" | sqlite3 "$dbFile")"
        if [ "$nStudFound" -ne "$(( $nArgs - 2 ))" ]; then
             echoYellow "Error: incorrect student id(s)!" | indent
        else
             echo "UPDATE students SET login_permission = $flag WHERE id IN ($studentIds)" | sqlite3 "$dbFile"
        fi
    elif checkCmd "$line" '^lpg (\d+ )+[tf]$'; then
        groupIds="$(echo "$line" | cut -d ' ' -f 2-"$(( nArgs - 1 ))" | tr ' ' ',')"
        flag="$(echo "$line" | cut -d ' ' -f "$nArgs" | tr 't' '1' | tr 'f' '0')"
        nGroupsFound="$(echo "SELECT COUNT(*) FROM groups WHERE id IN ($groupIds)" | sqlite3 "$dbFile")"
        if [ "$nGroupsFound" -ne "$(( $nArgs - 2 ))" ]; then
             echoYellow "Error: incorrect group id(s)!" | indent
        else
             echo "UPDATE students SET login_permission = $flag WHERE group_id IN ($groupIds)" | sqlite3 "$dbFile"
        fi
    elif checkCmd "$line" '^st \d+$'; then
        studentId="$(echo "$line" | cut -d ' ' -f 2)"
        n="$(echo "SELECT COUNT(*) FROM students WHERE id = $studentId" | sqlite3 "$dbFile")"
        if [ "$n" -eq 0 ]; then
            echoYellow 'Error: no such student id!' | indent
        else
            allTasks=($(echo "SELECT task_id FROM students_tasks WHERE student_id = $studentId ORDER BY task_id" | sqlite3 "$dbFile" | tr '\n' ' '))
            solvedTasks=""
            unsolvedTasks=""
            unstartedTasks=""
            for taskId in ${allTasks[*]}; do
                taskStatus="$(echo "SELECT status FROM results WHERE student_id = $studentId AND task_id = $taskId" | sqlite3 "$dbFile")"
                if [ "$taskStatus" = "1" ]; then
                    solvedTasks="$solvedTasks $taskId"
                elif [ "$taskStatus" = "0" ]; then
                    unsolvedTasks="$unsolvedTasks $taskId"
                else
                    unstartedTasks="$unstartedTasks $taskId"
                fi
            done
            echo -e "solved:\033[32m$solvedTasks\033[0m" | indent
            echo -e "unsolved:\033[33m$unsolvedTasks\033[0m" | indent
            echo -e "unstarted:\033[31m$unstartedTasks\033[0m" | indent
            if [ "${#allTasks[*]}" -gt 0 ]; then
                prevTaskClickCount="$(echo "SELECT prev_task_click_count FROM students WHERE id = $studentId" | sqlite3 "$dbFile")"
                nextTaskClickCount="$(echo "SELECT next_task_click_count FROM students WHERE id = $studentId" | sqlite3 "$dbFile")"
                currentTaskIndex="$(echo "((10^30)*${#allTasks[*]} + $nextTaskClickCount - $prevTaskClickCount) % ${#allTasks[*]}" | bc)"
                echo -e "current: \033[36m${allTasks[$currentTaskIndex]}\033[0m" | indent
            fi
        fi
    elif checkCmd "$line" '^st \d+ \d+$'; then
        studentId="$(echo "$line" | cut -d ' ' -f 2)"
        taskId="$(echo "$line" | cut -d ' ' -f 3)"
        resultId="$(echo "SELECT id FROM results WHERE student_id = $studentId AND task_id = $taskId" | sqlite3 "$dbFile")"

        if [ -z "$resultId" ]; then
            printNoResultReason "$studentId" "$taskId" | indent
        else
            description="$(echo "SELECT description FROM tasks WHERE id = $taskId" | sqlite3 "$dbFile")"
            descTmpPath="$(mktemp)"
            echo "$description" > "$descTmpPath"
            language="$(echo "SELECT language FROM tasks WHERE id = $taskId" | sqlite3 "$dbFile")"
            code="$(echo "SELECT code FROM results WHERE id = $resultId" | sqlite3 "$dbFile")"
            codeTmpPath="$(mktemp)"
            echo "$code" > "$codeTmpPath"
            hashCorrectAnswer="$(echo "SELECT answer FROM tasks WHERE id = $taskId" | sqlite3 "$dbFile")"
            runScript="$(echo "SELECT run_script FROM tasks WHERE id = $taskId" | sqlite3 "$dbFile")"
            studentId="teacher_as_student"
            pushd "$testDir" &> /dev/null
            echo "$code" > "work-tmp/code/${studentId}.txt"
            ./run-stud-code.sh "$studentId" "$answer" "$language" "$runScript"
            outTmpPath="$(mktemp)"
            cat "work-tmp/out/${studentId}.txt" | tail -n +2 > "$outTmpPath"
            pushd "work-tmp/stud-home/${studentId}" &> /dev/null
            imgsListTmpPath="$(mktemp)"
            for imgPath in *.{png,jpeg}; do
                if [ -f "$imgPath" ]; then
                    echo "$imgPath" >> "$imgsListTmpPath"
                fi
            done
            studImgsFehId=''
            if [ "$(cat "$imgsListTmpPath" | wc -l)" -gt 0 ]; then
                feh -f "$imgsListTmpPath" &
                studImgsFehId="$(ps --no-headers -p "$!" -o pid,lstart,comm)"
            fi
            popd &> /dev/null
            popd &> /dev/null
            batcat --paging=always --file-name 'description' "$descTmpPath" --file-name "code.$language" "$codeTmpPath" --file-name 'out' "$outTmpPath"
            if [ -n "$studImgsFehId" ]; then
                if ps -o pid,lstart,comm | grep "^${studImgsFehId}$" &> /dev/null; then
                    kill "$(echo "$studImgsFehId" | sed 's/^[[:space:]]*//' | cut -d ' ' -f 1)"
                fi
            fi
            rm "$descTmpPath" "$codeTmpPath" "$outTmpPath" "$imgsListTmpPath"
        fi
    elif checkCmd "$line" '^st \d+ \d+ set [tf]$'; then
        if [ "$serverPid" -ne -1 ]; then
            echoYellow "To execute this command, you must stop the server!"
        else
            studentId="$(echo "$line" | cut -d ' ' -f 2)"
            taskId="$(echo "$line" | cut -d ' ' -f 3)"
            flag="$(echo "$line" | cut -d ' ' -f 5 | tr 't' '1' | tr 'f' '0')"
            resultId="$(echo "SELECT id FROM results WHERE student_id = $studentId AND task_id = $taskId" | sqlite3 "$dbFile")"
            if [ -z "$resultId" ]; then
                printNoResultReason "$studentId" "$taskId" | indent
            else
                echo "UPDATE results SET status = $flag WHERE id = $resultId" | sqlite3 "$dbFile"
            fi
        fi
    elif checkCmd "$line" '^start \d+$'; then
        serverPort="$(echo "$line" | cut -d ' ' -f 2)"
        if [ "$serverPid" -ne -1 ]; then
            echoYellow "Error: server is already running!" | indent
        elif [ "$serverPort" -lt 1024 ] || [ "$serverPort" -gt 49151 ]; then
            echoYellow "Error: the port must be in the range from 1024 to 49151!"
        elif nc -z localhost "$serverPort"; then
            echoYellow "Error: port \"$serverPort\" is already in use!" | indent
        else
            readConfig
            logNumLine="$(cat "$logFile" | wc -l)"
            pushd "$testDir" &> /dev/null
            java -jar "$STS_SERVER_PATH" --server.port=$serverPort &>> "log.txt" &
            serverPid=$!
            popd &> /dev/null
            sleep 2
            curLogNumLine=$(cat "$logFile" | wc -l)
            while [ $curLogNumLine -gt $logNumLine ]
            do
                numNewLines=$(( $curLogNumLine - $logNumLine ))
                cat "$logFile" | tail -n $numNewLines | indent
                logNumLine=$curLogNumLine
                sleep 2
                curLogNumLine=$(cat "$logFile" | wc -l)
            done
            prompt="\033[32m($testDir|$serverPort)>> \033[0m"
        fi
    elif checkCmd "$line" '^stop$'; then
        if [ "$serverPid" -eq -1 ]; then
            echoYellow "Error: server not running!" | indent
        else
            kill "$serverPid"
            serverPid=-1
            prompt="\033[32m($testDir)>> \033[0m"
        fi
    elif checkCmd "$line" '^log$'; then
        curLogNumLine="$(cat "$logFile" | wc -l)"
        if [ $curLogNumLine -gt $logNumLine ]; then
            numNewLines=$(( $curLogNumLine - $logNumLine ))
            cat "$logFile" | tail -n $numNewLines | indent
            logNumLine=$curLogNumLine
        fi
    elif checkCmd "$line" '^inst [A-Za-z0-9-]+$'; then
        libName="$(echo "$line" | cut -d ' ' -f 2)"
        bwrap \
        --new-session \
        --unshare-all \
        --share-net \
        --ro-bind /usr /usr \
        --symlink /usr/bin /bin \
        --symlink /usr/lib /lib \
        --symlink /usr/lib64 /lib64 \
        --ro-bind /etc /etc \
        --dev /dev \
        --bind "$(realpath $testDir)/pyenv" /pyenv \
        bash -c ". /pyenv/bin/activate;pip install $libName; deactivate" | indent
    elif checkCmd "$line" '^ip$'; then
        ip -br address | indent
    elif checkCmd "$line" '^q$'; then
        quit 0
    elif checkCmd "$line" '^h$'; then
        echo 'g - print list of all student groups' | indent
        echo 's - print list of all students' | indent
        echo 's csv - print list of all students in csv format' | indent
        echo 'sg <group_ids> - display a list of students from the specified groups' | indent
        echo 'sg <group_ids> csv - display a list of students from the specified groups in csv format' | indent
        echo 'lp t|f - set the login permission flag for all students' | indent
        echo 'lps <student_ids> t|f - set the login permission flag for the specified students' | indent
        echo 'lpg <group_ids> t|f - set the login permission flag for all students in the specified groups' | indent
        echo "st <student_id> - show student task id's" | indent
        echo "st <student_id> <task_id> - run a student's task and show the description, code, and result (including images)" | indent
        echo "st <student_id> <task_id> set [tf] - change the status of a student's task" | indent
        echo 'start <port> - start a web server on the specified port' | indent
        echo 'stop - web server stop' | indent
        echo 'log - show the server log since the last start' | indent
        echo 'inst <python_package_name> - install python package into virtual environment inside sandbox' | indent
        echo 'ip - show IP addresses of host network interfaces' | indent
        echo 'q - exit' | indent
        echo 'h - print this help' | indent
    else
        if [ -n "$line" ]; then
            echoYellow "Error: invalid command, use help" | indent
        fi
    fi
    echo -en "$prompt"
done
quit 0
