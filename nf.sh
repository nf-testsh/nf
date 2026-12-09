#!/bin/bash

# --- 配置区 ---
URL="https://www.netflix.com/title/70143836" # 绝命毒师
UA="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

# 提前获取 Disney+ 所需的 Cookie 负载数据
Media_Cookie=$(curl -s --retry 3 --max-time 10 "https://raw.githubusercontent.com/1-stream/RegionRestrictionCheck/main/cookies")

Font_Red="\033[31m"
Font_Green="\033[32m"
Font_Yellow="\033[33m"
Font_Blue="\033[34m"
Font_Suffix="\033[0m"

# --- 核心检测函数 ---

# 1. Netflix 检测
Check_Netflix_Core() {
    local IP_VER=$1 
    local LABEL=""
    
    if [[ "$IP_VER" == "-4" ]]; then
        LABEL="[IPv4] Netflix:  "
    else
        LABEL="[IPv6] Netflix:  "
    fi
 
    local TEMP_BODY=$(mktemp)
    local STATUS_CODE=$(curl "$IP_VER" -r 0-10000 --no-keepalive -s -o "$TEMP_BODY" -w "%{http_code}" -L -A "$UA" --connect-timeout 5 --max-time 10 "$URL")

    if [[ "$STATUS_CODE" == "000" ]] || [[ -z "$STATUS_CODE" ]]; then
        echo -e "${LABEL} ${Font_Red}检测失败 (网络连接错误)${Font_Suffix}"
    elif [[ "$STATUS_CODE" == "404" ]]; then
        echo -e "${LABEL} ${Font_Yellow}您目前仅自制 (Originals Only)${Font_Suffix}"
    elif [[ "$STATUS_CODE" == "403" ]]; then
        echo -e "${LABEL} ${Font_Red}您目前不支持解锁 (Banned)${Font_Suffix}"
    elif [[ "$STATUS_CODE" == "200" ]]; then
        if grep -q "Oh no!" "$TEMP_BODY"; then
            echo -e "${LABEL} ${Font_Yellow}您目前仅自制 (Originals Only)${Font_Suffix}"
            rm -f "$TEMP_BODY"
            return
        fi

        if grep -q 'property="og:video"' "$TEMP_BODY" || \
           grep -q 'data-uia="episodes"' "$TEMP_BODY" || \
           grep -q 'playableVideo' "$TEMP_BODY"; then
            
            local REGION_URL=$(curl "$IP_VER" -fsSI -X GET -A "$UA" --max-time 5 --write-out %{redirect_url} --output /dev/null "https://www.netflix.com/login" 2>/dev/null)
            local REGION=$(echo "$REGION_URL" | cut -d '/' -f4 | cut -d '-' -f1 | tr '[:lower:]' '[:upper:]')
            
            if [[ -z "$REGION" ]]; then
                REGION="US"
            fi
            
            echo -e "${LABEL} ${Font_Green}完整解锁非自制剧 || (解锁地区: ${REGION})${Font_Suffix}"
        else
            echo -e "${LABEL} ${Font_Red}不支持解锁或仅支持自制${Font_Suffix}"
        fi
    else
        echo -e "${LABEL} ${Font_Red}检测异常(状态码: $STATUS_CODE)${Font_Suffix}"
    fi
    rm -f "$TEMP_BODY"
}

# 2. Disney+ 检测
Check_DisneyPlus_Core() {
    local IP_VER=$1
    local LABEL=""
    
    if [[ "$IP_VER" == "-4" ]]; then
        LABEL="[IPv4] Disney+:  "
    else
        LABEL="[IPv6] Disney+:  "
    fi

    if [ -z "$Media_Cookie" ]; then
        echo -e "${LABEL} ${Font_Red}检测失败 (缺少必要的 Cookie 负载文件)${Font_Suffix}"
        return
    fi

    local PreAssertion=$(curl $IP_VER --user-agent "$UA" -s --max-time 10 -X POST "https://disney.api.edge.bamgrid.com/devices" -H "authorization: Bearer ZGlzbmV5JmJyb3dzZXImMS4wLjA.Cu56AgSfBTDag5NiRA81oLHkDZfu5L3CKadnefEAY84" -H "content-type: application/json; charset=UTF-8" -d '{"deviceFamily":"browser","applicationRuntime":"chrome","deviceProfile":"windows","attributes":{}}' 2>&1)
    
    if [[ "$PreAssertion" == "curl"* ]] || [[ -z "$PreAssertion" ]]; then
        echo -e "${LABEL} ${Font_Red}检测失败 (网络连接错误[1])${Font_Suffix}"
        return
    fi

    local assertion=$(echo "$PreAssertion" | grep -Eo '"assertion":"[^"]*"' | cut -d'"' -f4)
    local PreDisneyCookie=$(echo "$Media_Cookie" | sed -n '1p')
    local disneycookie=$(echo "$PreDisneyCookie" | sed "s/DISNEYASSERTION/${assertion}/g")
    
    local TokenContent=$(curl $IP_VER --user-agent "$UA" -s --max-time 10 -X POST "https://disney.api.edge.bamgrid.com/token" -H "authorization: Bearer ZGlzbmV5JmJyb3dzZXImMS4wLjA.Cu56AgSfBTDag5NiRA81oLHkDZfu5L3CKadnefEAY84" -d "$disneycookie" 2>&1)
    
    if [[ "$TokenContent" == "curl"* ]]; then
        echo -e "${LABEL} ${Font_Red}检测失败 (网络连接错误[2])${Font_Suffix}"
        return
    fi

    local isBanned=$(echo "$TokenContent" | grep 'forbidden-location')
    local is403=$(echo "$TokenContent" | grep '403 ERROR')

    if [ -n "$isBanned" ] || [ -n "$is403" ]; then
        echo -e "${LABEL} ${Font_Red}不支持解锁 (Banned)${Font_Suffix}"
        return
    fi

    local fakecontent=$(echo "$Media_Cookie" | sed -n '8p')
    local refreshToken=$(echo "$TokenContent" | grep -Eo '"refresh_token":"[^"]*"' | cut -d'"' -f4)
    local disneycontent=$(echo "$fakecontent" | sed "s/ILOVEDISNEY/${refreshToken}/g")
    
    local tmpresult=$(curl $IP_VER --user-agent "$UA" -X POST -sSL --max-time 10 "https://disney.api.edge.bamgrid.com/graph/v1/device/graphql" -H "authorization: ZGlzbmV5JmJyb3dzZXImMS4wLjA.Cu56AgSfBTDag5NiRA81oLHkDZfu5L3CKadnefEAY84" -d "$disneycontent" 2>&1)
    
    if [[ "$tmpresult" == "curl"* ]]; then
        echo -e "${LABEL} ${Font_Red}检测失败 (网络连接错误[3])${Font_Suffix}"
        return
    fi

    local previewchecktmp=$(curl $IP_VER -s -o /dev/null -L --max-time 10 -w '%{url_effective}\n' "https://www.disneyplus.com")
    if [[ "$previewchecktmp" == "curl"* ]]; then
        echo -e "${LABEL} ${Font_Red}检测失败 (网络连接错误[4])${Font_Suffix}"
        return
    fi
    
    local previewcheck=$(echo "$previewchecktmp" | grep 'preview')
    local isUnavailable=$(echo "$previewcheck" | grep 'unavailable')
    local region=$(echo "$tmpresult" | grep -Eo '"countryCode":"[^"]*"' | head -n 1 | cut -d'"' -f4)
    local inSupportedLocation=$(echo "$tmpresult" | grep -Eo '"inSupportedLocation":(true|false)' | head -n 1 | cut -d':' -f2 | tr -d '}')

    if [[ "$region" == "JP" ]]; then
        echo -e "${LABEL} ${Font_Green}已解锁 (解锁地区: JP)${Font_Suffix}"
    elif [ -n "$region" ] && [[ "$inSupportedLocation" == "false" ]] && [ -z "$isUnavailable" ]; then
        echo -e "${LABEL} ${Font_Yellow}即将支持 (解锁地区: $region)${Font_Suffix}"
    elif [ -n "$region" ] && [ -n "$isUnavailable" ]; then
        echo -e "${LABEL} ${Font_Red}不支持解锁 (Unavailable)${Font_Suffix}"
    elif [ -n "$region" ] && [[ "$inSupportedLocation" == "true" ]]; then
        echo -e "${LABEL} ${Font_Green}已解锁 (解锁地区: $region)${Font_Suffix}"
    elif [ -z "$region" ]; then
        echo -e "${LABEL} ${Font_Red}不支持解锁 (Unknown)${Font_Suffix}"
    else
        echo -e "${LABEL} ${Font_Red}检测异常${Font_Suffix}"
    fi
}

# 3. YouTube Premium 检测
Check_YouTube_Premium_Core() {
    local IP_VER="$1"
    local LABEL="[IPv${IP_VER#-}] YouTube:   "
    local TEMP_BODY
    local STATUS_CODE
    local region

    TEMP_BODY=$(mktemp) || return 1
    
    if ! STATUS_CODE=$(curl "$IP_VER" \
        --user-agent "$UA" \
        --connect-timeout 5 \
        --max-time 10 \
        --retry 1 \
        --compressed \
        -sSL \
        -H "Accept-Language: en-US,en;q=0.9" \
        -b "CONSENT=YES+cb.20220301-11-p0.en+FX+700; SOCS=CAI" \
        -o "$TEMP_BODY" \
        -w "%{http_code}" \
        "https://www.youtube.com/premium"); then

        echo -e "${LABEL}${Font_Red}检测失败 (网络连接错误)${Font_Suffix}"
        rm -f "$TEMP_BODY"
        return
    fi
    region=$(grep -Eo '"GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' \
        "$TEMP_BODY" | head -n 1 | cut -d'"' -f4)
    if [[ -z "$region" ]]; then
        region=$(grep -Eo '"countryCode"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' \
            "$TEMP_BODY" | head -n 1 | cut -d'"' -f4)
    fi

    if [[ -z "$region" ]]; then
        region=$(grep -Eo '"gl"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' \
            "$TEMP_BODY" | head -n 1 | cut -d'"' -f4)
    fi

    if [[ "$STATUS_CODE" == "200" && -s "$TEMP_BODY" ]]; then

        if [[ -n "$region" ]]; then
            echo -e "${LABEL}${Font_Green}已解锁 (解锁地区: $region)${Font_Suffix}"
        else
            echo -e "${LABEL}${Font_Green}已解锁 (解锁地区: Unknown)${Font_Suffix}"
        fi

    elif [[ "$STATUS_CODE" == "403" ]]; then
        echo -e "${LABEL}${Font_Red}不支持解锁 (HTTP 403)${Font_Suffix}"

    elif [[ "$STATUS_CODE" == "429" ]]; then
        echo -e "${LABEL}${Font_Yellow}请求频率受限 (HTTP 429)${Font_Suffix}"

    elif [[ "$STATUS_CODE" == "000" ]]; then
        echo -e "${LABEL}${Font_Red}检测失败 (网络连接错误)${Font_Suffix}"

    else
        echo -e "${LABEL}${Font_Red}不支持解锁 (HTTP $STATUS_CODE)${Font_Suffix}"
    fi

    rm -f "$TEMP_BODY"
}

# --- 主程序执行 ---

echo "-------------------------------------"
echo -e "* 流媒体解锁检测 By nfdns.top"
echo "-------------------------------------"

Check_Netflix_Core "-4"
Check_DisneyPlus_Core "-4"
Check_YouTube_Premium_Core "-4"

if curl -6 -s --head --max-time 3 "http://ipv6.google.com" > /dev/null 2>&1; then
    echo "-------------------------------------"
    Check_Netflix_Core "-6"
    Check_DisneyPlus_Core "-6"
    Check_YouTube_Premium_Core "-6"
fi

echo "-------------------------------------"
