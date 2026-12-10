#!/bin/bash

# pushplus 推送配置（沿用之前的推送通道）
TOKEN="${PUSHPLUS_TOKEN:-}"          # 从环境变量读取，或直接改成自己的 token
API="https://www.pushplus.plus/send"

MAX_NUMBER=10          # 每次检查的新短信数量
INTERVAL_TIME=10       # 检查新短信间隔时间(秒)
DELAY_TIME=50          # 启动后延时时间(秒)
SMS_DIR="/mnt/data/sms/sms_read"
CA_FILE="/home/vn007/cacert.pem"
LOG_FILE="/home/vn007/vn007.log"

# 把字符串转成 JSON 合法值（转义反斜杠、双引号、换行）
json_escape() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | sed ':a;N;$!ba;s/\n/\\n/g'
}

# 发送通知函数（pushplus）
# $1=正文 $2=号码+时间 $3=标题（可选，默认用发送方号码做标题）
sendNotice() {
    local content="$1"
    local description="$2"
    local title="$3"
    [ -z "$title" ] && title="短信 · ${description%% *}"

    # 拼接正文：号码 + 时间 + 内容
    local body="号码: $description"$'\n'"内容: $content"
    local body_esc=$(json_escape "$body")

    local json_data="{\"token\":\"$TOKEN\",\"title\":\"$title\",\"content\":\"$body_esc\",\"template\":\"txt\"}"

    local curl_opts=(-X POST -H "Content-Type: application/json" -d "$json_data" --max-time 30)
    if [ -f "$CA_FILE" ]; then
        curl_opts+=(--cacert "$CA_FILE")
    else
        curl_opts+=(--insecure)
    fi

    local response
    response=$(curl "${curl_opts[@]}" "$API" 2>/dev/null)
    local curl_exit_code=$?

    if [ $curl_exit_code -eq 0 ] && [ -n "$response" ]; then
        local code=$(echo "$response" | grep -o '"code":[^,}]*' | cut -d':' -f2 | tr -d ' "')
        if [ "$code" = "200" ]; then
            echo "[$(date "+%Y-%m-%d %H:%M:%S")] 推送成功：$description" >> "$LOG_FILE"
            return 0
        else
            local msg=$(echo "$response" | grep -o '"msg":"[^"]*"' | cut -d'"' -f4)
            echo "[$(date "+%Y-%m-%d %H:%M:%S")] 推送失败：code=$code msg=$msg（$description）" >> "$LOG_FILE"
            return 1
        fi
    else
        echo "[$(date "+%Y-%m-%d %H:%M:%S")] 推送失败：网络请求异常（curl退出码：$curl_exit_code）" >> "$LOG_FILE"
        return 1
    fi
}

# 将短信标记为已读（status 字段 0 -> 1）
mark_as_read() {
    local file_path="$1"
    awk '{$2=1; print}' "$file_path" > "$file_path.tmp" && mv "$file_path.tmp" "$file_path"
    return $?
}

# 检查短信函数
checkSMS() {
    local files=($(ls -1v "$SMS_DIR" 2>/dev/null | grep -E '^[0-9]+$' | sort -nr | head -n $MAX_NUMBER | sort -n))
    if [ ${#files[@]} -eq 0 ]; then
        return 0
    fi

    for file in "${files[@]}"; do
        local path="$SMS_DIR/$file"

        if [ ! -r "$path" ]; then
            echo "[$(date "+%Y-%m-%d %H:%M:%S")] 警告：文件 $path 不存在或不可读，已跳过" >> "$LOG_FILE"
            continue
        fi

        # 去换行、去回车
        local content_with_newlines_replaced
        content_with_newlines_replaced=$(sed ':a;N;$!ba;s/\n/  /g' "$path" | tr -d '\r')
        if [ -z "$content_with_newlines_replaced" ]; then
            continue
        fi

        # 解析字段：id status sender date time content
        local id status sender date time sms_content
        read -r id status sender date time sms_content <<< "$content_with_newlines_replaced"
        if [ -z "$id" ] || [ -z "$status" ] || [ -z "$sender" ] || [ -z "$date" ] || [ -z "$time" ] || ! [[ "$status" =~ ^[0-1]$ ]]; then
            echo "[$(date "+%Y-%m-%d %H:%M:%S")] 警告：文件 $path 格式不正确，已跳过" >> "$LOG_FILE"
            continue
        fi

        # 只处理未读短信
        if [ "$status" -eq 0 ]; then
            local push_description="$sender $date $time"
            echo "[$(date "+%Y-%m-%d %H:%M:%S")] 发现新短信（文件：$file）：$push_description" >> "$LOG_FILE"

            if sendNotice "$sms_content" "$push_description"; then
                if mark_as_read "$path"; then
                    echo "[$(date "+%Y-%m-%d %H:%M:%S")] 短信 $file 已标记为已读" >> "$LOG_FILE"
                else
                    echo "[$(date "+%Y-%m-%d %H:%M:%S")] 警告：短信 $file 标记已读失败" >> "$LOG_FILE"
                fi
            fi
        fi
    done
    return 0
}

# 主程序
main() {
    > "$LOG_FILE"
    echo "[$(date "+%Y-%m-%d %H:%M:%S")] vn007短信转发脚本启动" >> "$LOG_FILE"

    sleep $DELAY_TIME

    local start_time=$(date "+%Y-%m-%d %H:%M:%S")
    sendNotice "转发进程已启动" "启动时间：$start_time" "CPE 短信转发已上线"
    echo "[$(date "+%Y-%m-%d %H:%M:%S")] 已发送启动通知" >> "$LOG_FILE"

    while true; do
        checkSMS
        sleep $INTERVAL_TIME
    done
}

main
