#!/bin/bash

# --- 配置 ---
Font_Red="\033[31m"
Font_Green="\033[32m"
Font_Yellow="\033[33m"
Font_Blue="\033[34m"
Font_Suffix="\033[0m"

UA_Browser="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

IP_VER="-4"

# --- 请求函数 ---
curl_get() {
    curl $IP_VER --user-agent "${UA_Browser}" \
         -H "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8" \
         -H "Accept-Language: en-US,en;q=0.9" \
         -s --max-time 10 "$1"
}

# --- ChatGPT ---
Check_ChatGPT() {
    local ios_result=$(curl_get "https://ios.chat.openai.com/public-api/mobile/server_status/v1")
    local trace_result=$(curl_get "https://chatgpt.com/cdn-cgi/trace")
    local region=$(echo "$trace_result" | grep "loc=" | cut -d= -f2)
    local cf_details=$(echo "$ios_result" | sed -n 's/.*"cf_details"\s*:\s*"\([^"]*\)".*/\1/p')

    if echo "$ios_result" | grep -qE "unsupported_country|vpn_detected"; then
        echo -e "ChatGPT:\t\t${Font_Red}No${Font_Suffix}"
        return
    fi
    
    if [[ "$cf_details" == *"(1)"* ]] || [[ "$cf_details" == *"(2)"* ]]; then
        echo -e "ChatGPT:\t\t${Font_Yellow}Web Only (ISP Blocked)${Font_Suffix}"
        return
    fi

    if [ -n "$region" ]; then
        echo -e "ChatGPT:\t\t${Font_Green}Yes (Region: ${region})${Font_Suffix}"
    elif [[ "$ios_result" == *"status"* ]]; then
        echo -e "ChatGPT:\t\t${Font_Green}Yes${Font_Suffix}"
    else
        echo -e "ChatGPT:\t\t${Font_Red}No${Font_Suffix}"
    fi
}

# --- Sora ---
Check_Sora() {
    local region=""
    for i in {1..3}; do
        local trace_result=$(curl_get "https://sora.com/cdn-cgi/trace")
        region=$(echo "$trace_result" | grep "loc=" | cut -d= -f2)
        
        if [ -n "$region" ]; then
            break
        fi
        sleep 0.5
    done

    if [ -n "$region" ]; then
        echo -e "Sora:\t\t\t${Font_Green}Yes (Region: ${region})${Font_Suffix}"
        return
    fi

    local login_check=$(curl $IP_VER --user-agent "${UA_Browser}" -sLI --max-time 10 -o /dev/null -w "%{http_code}" "https://sora.com/")
    if [[ "$login_check" == "200" ]] || [[ "$login_check" == "302" ]]; then
        echo -e "Sora:\t\t\t${Font_Green}Yes${Font_Suffix}"
    else
        echo -e "Sora:\t\t\t${Font_Red}No${Font_Suffix}"
    fi
}

# --- Gemini ---
Check_Gemini() {
    local tmpresult=$(curl_get "https://gemini.google.com")
    local countrycode=$(echo "$tmpresult" | sed -n 's/.*,2,1,200,"\([A-Z]\{2,3\}\)".*/\1/p' | head -n 1)
    
    if [ -z "$tmpresult" ]; then
        echo -e "Google Gemini:\t\t${Font_Red}Failed${Font_Suffix}"
        return
    fi

    if echo "$tmpresult" | grep -q '45631641,null,true'; then
        echo -e "Google Gemini:\t\t${Font_Green}Yes (Region: ${countrycode:-Unknown})${Font_Suffix}"
    elif [[ -n "$countrycode" ]] && [[ "$countrycode" != "CN" ]]; then
        echo -e "Google Gemini:\t\t${Font_Green}Yes (Region: $countrycode)${Font_Suffix}"
    else
        echo -e "Google Gemini:\t\t${Font_Red}No${Font_Suffix}"
    fi
}

# --- Claude ---
Check_Claude() {
    local trace=$(curl $IP_VER -s -A "${UA_Browser}" --max-time 10 "https://claude.ai/cdn-cgi/trace")
    local countrycode=$(echo "$trace" | sed -n 's/^loc=\([A-Z]\{2\}\).*/\1/p' | head -n 1)

    local response=$(curl $IP_VER -s -L -A "${UA_Browser}" -o /dev/null -w '%{url_effective}' --max-time 10 "https://claude.ai/login")

    if [ -z "$response" ]; then
        echo -e "Claude AI:\t\t${Font_Red}Failed${Font_Suffix}"
        return
    fi

    if [[ "$response" == *"unavailable"* ]]; then
        echo -e "Claude AI:\t\t${Font_Red}No (Region: ${countrycode:-Unknown})${Font_Suffix}"
    elif [[ "$response" == *"claude.ai/login"* ]] || [[ "$response" == "https://claude.ai/" ]]; then
        echo -e "Claude AI:\t\t${Font_Green}Yes (Region: ${countrycode:-Unknown})${Font_Suffix}"
    else
        echo -e "Claude AI:\t\t${Font_Yellow}Unknown (Region: ${countrycode:-Unknown})${Font_Suffix}"
    fi
}

# --- Copilot ---
Check_Copilot() {
    local raw_output=$(curl $IP_VER -s -L -A "${UA_Browser}" -w "\n%{url_effective}" --max-time 10 "https://copilot.com/")
    local url_effect=$(echo "$raw_output" | tail -n 1)  
    if [[ "$url_effect" == *"cn.bing.com"* ]] || [[ "$url_effect" == *"bing.com"* && "$url_effect" != *"copilot"* ]]; then
        echo -e "Microsoft Copilot:\t${Font_Red}No (Region Redirected)${Font_Suffix}"
        return
    fi 
    if echo "$raw_output" | grep -iqE "region not supported|not available in your country"; then
        echo -e "Microsoft Copilot:\t${Font_Red}No (Region Blocked)${Font_Suffix}"
        return
    fi
    if [[ "$url_effect" == *"copilot.com"* ]]; then
        echo -e "Microsoft Copilot:\t${Font_Green}Yes${Font_Suffix}"
    else
        echo -e "Microsoft Copilot:\t${Font_Red}No${Font_Suffix}"
    fi
}


# --- 封装 ---
Run_Test_Suite() {
    Check_ChatGPT
    Check_Sora
    Check_Gemini
    Check_Claude
    Check_Copilot
}

# --- 主程序 ---

HAS_IPV6=false
if curl -6 -s --head --max-time 3 "http://ipv6.google.com" > /dev/null 2>&1; then
    HAS_IPV6=true
fi

echo "-------------------------------------"
echo -e "*AI解锁检测 By nfdns.top"
echo "-------------------------------------"

echo -e "${Font_Blue}>> Checking IPv4 Networks...${Font_Suffix}"
IP_VER="-4"
Run_Test_Suite

if [ "$HAS_IPV6" = true ]; then
    echo "-------------------------------------"
    echo -e "${Font_Blue}>> Checking IPv6 Networks...${Font_Suffix}"
    IP_VER="-6"
    Run_Test_Suite
fi
echo "-------------------------------------"
