#!/bin/sh
# SCUNET auto-login script for OpenWrt/iStoreOS (POSIX sh + curl + openssl)
# Based on The-Brotherhood-of-SCU/scunet-autologin-sh, hardened for SCU ePortal:
#   - Supports both http:// and https:// portal redirects
#   - Double URL-encoding for queryString and service (matching SCU login_bch.js)
#   - Dynamic RSA zero-padded encryption (passwordEncrypt=true) via openssl
#   - Dual-target ping check + exponential backoff + sanitized persistent log
#   - Never logs passwords, cookies, or tokens

SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd || dirname "$0")"
CONFIG_FILE="${SCUNET_CONFIG:-$SCRIPT_DIR/scunet_config.conf}"
LOG_FILE="${SCUNET_LOG:-$SCRIPT_DIR/scunet_login.log}"
MAX_LOG_LINES=500
KEEP_LOG_LINES=300

# Defaults
MAIN_URL="http://192.168.2.135/"
PORTAL_URL="https://netportal.scu.edu.cn/"
USERID=""
PASSWORD=""
SERVICE="CHINATELECOM"
PING_HOSTS="223.5.5.5 119.29.29.29"
PING_ATTEMPTS=3
PING_TIMEOUT=2
PING_INTERVAL=2
CHECK_INTERVAL=5
HEALTHY_LOG_INTERVAL=300
MAX_ATTEMPTS_ALLOWED=0

USER_AGENT="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
CONTENT_TYPE="application/x-www-form-urlencoded; charset=UTF-8"

LAST_HEALTHY_LOG_TIME=0
WORK_DIR=""

log_msg() {
    level="$1"
    shift
    msg="$*"
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    line="$ts [$level] $msg"
    printf '%s\n' "$line" >&2
    logger -t scunet-login "[$level] $msg" 2>/dev/null || true
    if [ -n "$LOG_FILE" ]; then
        umask 077
        printf '%s\n' "$line" >> "$LOG_FILE" 2>/dev/null || true
        chmod 600 "$LOG_FILE" 2>/dev/null || true
        lines="$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)"
        if [ "$lines" -gt "$MAX_LOG_LINES" ] 2>/dev/null; then
            tail -n "$KEEP_LOG_LINES" "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null && \
                mv "${LOG_FILE}.tmp" "$LOG_FILE" && chmod 600 "$LOG_FILE" 2>/dev/null || true
        fi
    fi
}

trim() {
    printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

load_config() {
    if [ ! -f "$CONFIG_FILE" ]; then
        log_msg "ERROR" "Config file not found: $CONFIG_FILE"
        exit 1
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        trimmed="$(trim "$line")"
        case "$trimmed" in
            ''|\#*) continue ;;
            *=*) ;;
            *) continue ;;
        esac
        key="$(trim "${trimmed%%=*}")"
        val="$(trim "${trimmed#*=}")"
        case "$val" in
            \"*\") val="${val#\"}"; val="${val%\"}" ;;
            \'*\') val="${val#\'}"; val="${val%\'}" ;;
        esac
        case "$key" in
            MAIN_URL) MAIN_URL="$val" ;;
            PORTAL_URL) PORTAL_URL="$val" ;;
            USERID) USERID="$val" ;;
            PASSWORD) PASSWORD="$val" ;;
            SERVICE) SERVICE="$val" ;;
            PING_HOSTS) PING_HOSTS="$val" ;;
            PING_HOST) PING_HOSTS="$val" ;;
            PING_ATTEMPTS) PING_ATTEMPTS="$val" ;;
            PING_TIMEOUT) PING_TIMEOUT="$val" ;;
            PING_INTERVAL) PING_INTERVAL="$val" ;;
            CHECK_INTERVAL) CHECK_INTERVAL="$val" ;;
            HEALTHY_LOG_INTERVAL) HEALTHY_LOG_INTERVAL="$val" ;;
            MAX_ATTEMPTS_ALLOWED) MAX_ATTEMPTS_ALLOWED="$val" ;;
        esac
    done < "$CONFIG_FILE"

    case "$MAIN_URL" in */) ;; *) MAIN_URL="$MAIN_URL/" ;; esac
    case "$PORTAL_URL" in */) ;; *) PORTAL_URL="$PORTAL_URL/" ;; esac

    if [ -z "$USERID" ] || [ -z "$PASSWORD" ]; then
        log_msg "ERROR" "USERID or PASSWORD is empty in $CONFIG_FILE"
        exit 1
    fi
}

init_work_dir() {
    WORK_DIR="$(mktemp -d /tmp/scunet_login.XXXXXX 2>/dev/null || echo "/tmp/scunet_login_$$")"
    mkdir -p "$WORK_DIR"
    chmod 700 "$WORK_DIR"
}

cleanup() {
    [ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR"
}

trap 'log_msg "INFO" "Exiting on signal"; cleanup; exit 0' INT TERM
trap 'cleanup' EXIT

check_online() {
    i=1
    while [ "$i" -le "$PING_ATTEMPTS" ]; do
        for host in $PING_HOSTS; do
            if ping -c 1 -W "$PING_TIMEOUT" "$host" >/dev/null 2>&1; then
                return 0
            fi
        done
        if [ "$i" -lt "$PING_ATTEMPTS" ]; then
            sleep "$PING_INTERVAL"
        fi
        i=$((i + 1))
    done
    return 1
}

url_encode_once() {
    # RFC 3986 percent-encoding using POSIX awk (zero external deps like jq/perl)
    printf '%s' "$1" | awk '
    BEGIN {
        for (i = 0; i < 256; i++) ord[sprintf("%c", i)] = i
    }
    {
        line = $0
        for (i = 1; i <= length(line); i++) {
            c = substr(line, i, 1)
            if (c ~ /[A-Za-z0-9_.~-]/) printf "%s", c
            else printf "%%%02X", ord[c]
        }
    }'
}

url_encode_double() {
    once="$(url_encode_once "$1")"
    url_encode_once "$once"
}

get_service_double_encoded() {
    # Matching SCU login_bch.js: encodeURIComponent(encodeURIComponent(serviceName))
    case "$SERVICE" in
        CHINATELECOM|"电信出口"|"中国电信")
            printf '%s' "%25E7%2594%25B5%25E4%25BF%25A1%25E5%2587%25BA%25E5%258F%25A3"
            ;;
        CHINAMOBILE|"移动出口"|"中国移动")
            printf '%s' "%25E7%25A7%25BB%25E5%258A%25A8%25E5%2587%25BA%25E5%258F%25A3"
            ;;
        CHINAUNICOM|"联通出口"|"中国联通")
            printf '%s' "%25E8%2581%2594%25E9%2580%259A%25E5%2587%25BA%25E5%258F%25A3"
            ;;
        EDUNET|internet|"校园网")
            printf '%s' "internet"
            ;;
        *)
            url_encode_double "$SERVICE"
            ;;
    esac
}

make_abs_url() {
    loc="$1"
    base="$2"
    case "$loc" in
        http://*|https://*) printf '%s\n' "$loc" ;;
        /*)
            origin="$(printf '%s\n' "$base" | sed 's#^\(https\{0,1\}://[^/]*\).*#\1#')"
            printf '%s%s\n' "$origin" "$loc"
            ;;
        *)
            printf '%s/%s\n' "${base%/*}" "$loc"
            ;;
    esac
}

extract_index_url() {
    # Matches both http:// and https:// eportal/index.jsp?... (or index.jsp?wlanuserip=...)
    url="$(grep -oE 'https?://[^"'\'' <>]*eportal/index\.jsp\?[^"'\'' <>]*' "$1" | head -n 1 | tr -d '\r\n')"
    if [ -z "$url" ]; then
        url="$(grep -oE 'https?://[^"'\'' <>]*index\.jsp\?[^"'\'' <>]*wlanuserip=[^"'\'' <>]*' "$1" | head -n 1 | tr -d '\r\n')"
    fi
    printf '%s' "$url"
}

sanitize_diag() {
    printf '%s' "$1" \
        | tr '\r\n\t' '   ' \
        | sed -E \
            -e 's/(mac|wlanuserip|nasip|userIndex|JSESSIONID|token|password|pwd)=[^&;"'\'' <>]*/\1=[REDACTED]/Ig' \
            -e 's/[[:space:]]+/ /g' \
        | cut -c1-120
}

follow_probe() {
    start_url="$1"
    cookie_jar="$2"
    hdr="$WORK_DIR/hdr"
    body="$WORK_DIR/body"
    diag_file="$WORK_DIR/probe_diag"
    cur="$start_url"
    hop=0
    while [ "$hop" -lt 6 ]; do
        hop=$((hop + 1))
        : > "$hdr"; : > "$body"
        http_code="$(curl -sS --noproxy '*' -D "$hdr" -o "$body" -w '%{http_code}' \
             -H "Accept: */*" \
             -H "User-Agent: $USER_AGENT" \
             -b "$cookie_jar" -c "$cookie_jar" \
             --connect-timeout 6 --max-time 12 \
             "$cur" 2>"$WORK_DIR/curl_err")"
        curl_rc=$?
        if [ "$curl_rc" -ne 0 ]; then
            cerr="$(sanitize_diag "$(cat "$WORK_DIR/curl_err" 2>/dev/null)")"
            printf '[%s h%d curl_rc=%d err=%s] ' "$start_url" "$hop" "$curl_rc" "$cerr" >> "$diag_file"
            return 1
        fi

        loc="$(sed -n 's/^[Ll][Oo][Cc][Aa][Tt][Ii][Oo][Nn]:[[:space:]]*//p' "$hdr" | head -n 1 | tr -d '\r\n')"
        if [ -n "$loc" ]; then
            abs="$(make_abs_url "$loc" "$cur")"
            case "$abs" in
                *eportal/index.jsp\?*) printf '%s\n' "$abs"; return 0 ;;
                *success.jsp*userIndex=*) printf '%s\n' "$abs"; return 0 ;;
                *redirectortosuccess.jsp*)
                    printf '[%s h%d http=%s online_redirect=%s] ' "$start_url" "$hop" "$http_code" "$(sanitize_diag "$abs")" >> "$diag_file"
                    return 2
                    ;;
            esac
            cur="$abs"
            continue
        fi

        found="$(extract_index_url "$body")"
        if [ -n "$found" ]; then
            printf '%s\n' "$found"
            return 0
        fi

        href="$(grep -oE "location\.href[[:space:]]*=[[:space:]]*['\"][^'\"]+['\"]" "$body" | head -n 1 | sed -E "s/.*['\"]([^'\"]+)['\"].*/\1/")"
        if [ -n "$href" ] && [ "$href" != "$cur" ]; then
            abs="$(make_abs_url "$href" "$cur")"
            case "$abs" in
                *eportal/index.jsp\?*) printf '%s\n' "$abs"; return 0 ;;
                *123\.123\.123\.123*)
                    printf '[%s h%d http=%s online_js=123.123.123.123] ' "$start_url" "$hop" "$http_code" >> "$diag_file"
                    return 2
                    ;;
            esac
            cur="$abs"
            continue
        fi

        body_snip="$(sanitize_diag "$(cat "$body" 2>/dev/null)")"
        printf '[%s h%d http=%s body=%s] ' "$start_url" "$hop" "${http_code:-0}" "$body_snip" >> "$diag_file"
        break
    done
    return 1
}

discover_login_url() {
    cookie_jar="$1"
    diag_file="$WORK_DIR/probe_diag"
    : > "$diag_file"
    saw_online=0
    for probe in "$MAIN_URL" "http://119.29.29.29/" "http://captive.apple.com/hotspot-detect.html"; do
        url="$(follow_probe "$probe" "$cookie_jar")"
        rc=$?
        if [ "$rc" -eq 0 ] && [ -n "$url" ]; then
            printf '%s\n' "$url"
            return 0
        fi
        [ "$rc" -eq 2 ] && saw_online=1
    done
    diag="$(cat "$diag_file" 2>/dev/null | cut -c1-480)"
    [ -n "$diag" ] && log_msg "WARN" "Probe diagnostics: $diag"
    [ "$saw_online" -eq 1 ] && return 2
    return 1
}

json_get_str() {
    printf '%s' "$1" | grep -oE "\"$2\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n 1 | sed -E "s/\"$2\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"/\1/"
}

hex_to_bin() {
    hex="$(printf '%s' "$1" | tr -d ' \n\r\t')"
    # BusyBox ash safe: avoid xargs -0 dependency by calling printf directly via command substitution
    esc="$(printf '%s' "$hex" | awk '{for (i=1;i<=length($0);i+=2) printf "\\%03o", ("0x" substr($0,i,2))+0}')"
    printf '%b' "$esc"
}

der_len() {
    n="$1"
    if [ "$n" -lt 128 ]; then
        printf '%02x' "$n"
    elif [ "$n" -lt 256 ]; then
        printf '81%02x' "$n"
    else
        printf '82%04x' "$n"
    fi
}

build_rsa_pub_der() {
    mod_hex="$(printf '%s' "$1" | tr -d ' \n\r\t' | tr 'A-F' 'a-f')"
    exp_hex="$(printf '%s' "$2" | tr -d ' \n\r\t' | tr 'A-F' 'a-f')"
    out_file="$3"

    [ $(( ${#mod_hex} % 2 )) -eq 1 ] && mod_hex="0$mod_hex"
    [ $(( ${#exp_hex} % 2 )) -eq 1 ] && exp_hex="0$exp_hex"

    first_m="$(printf '%s' "$mod_hex" | cut -c1-2)"
    case "$first_m" in [89a-f]*) mod_hex="00$mod_hex" ;; esac
    first_e="$(printf '%s' "$exp_hex" | cut -c1-2)"
    case "$first_e" in [89a-f]*) exp_hex="00$exp_hex" ;; esac

    mod_len=$(( ${#mod_hex} / 2 ))
    exp_len=$(( ${#exp_hex} / 2 ))

    mod_tlv="02$(der_len "$mod_len")$mod_hex"
    exp_tlv="02$(der_len "$exp_len")$exp_hex"
    seq_body="${mod_tlv}${exp_tlv}"
    seq_tlv="30$(der_len $(( ${#seq_body} / 2 )))$seq_body"

    bit_body="00$seq_tlv"
    bit_tlv="03$(der_len $(( ${#bit_body} / 2 )))$bit_body"

    alg_id="300d06092a864886f70d0101010500"
    spki_body="${alg_id}${bit_tlv}"
    spki_hex="30$(der_len $(( ${#spki_body} / 2 )))$spki_body"

    hex_to_bin "$spki_hex" > "$out_file"
}

rsa_encrypt_password() {
    plain_text="$1"
    mod_hex="$2"
    exp_hex="$3"

    mod_hex_clean="$(printf '%s' "$mod_hex" | tr -d ' \n\r\t' | tr 'A-F' 'a-f')"
    [ $(( ${#mod_hex_clean} % 2 )) -eq 1 ] && mod_hex_clean="0$mod_hex_clean"
    mod_bytes=$(( ${#mod_hex_clean} / 2 ))

    pub_der="$WORK_DIR/pub.der"
    in_bin="$WORK_DIR/in.bin"
    out_bin="$WORK_DIR/out.bin"

    build_rsa_pub_der "$mod_hex_clean" "$exp_hex" "$pub_der" || return 1

    plain_len="$(printf '%s' "$plain_text" | wc -c | tr -d ' ')"
    pad_len=$((mod_bytes - plain_len))
    if [ "$pad_len" -lt 0 ]; then
        log_msg "ERROR" "Password+MAC length ($plain_len) exceeds RSA modulus bytes ($mod_bytes)"
        return 1
    fi

    : > "$in_bin"
    i=0
    while [ "$i" -lt "$pad_len" ]; do
        printf '\000' >> "$in_bin"
        i=$((i + 1))
    done
    printf '%s' "$plain_text" >> "$in_bin"

    openssl pkeyutl -encrypt -pubin -inkey "$pub_der" -keyform DER \
        -pkeyopt rsa_padding_mode:none -in "$in_bin" -out "$out_bin" 2>/dev/null || {
        rm -f "$in_bin" "$out_bin" "$pub_der"
        return 1
    }

    cipher_hex="$(hexdump -ve '1/1 "%02x"' "$out_bin")"
    rm -f "$in_bin" "$out_bin" "$pub_der"
    printf '%s' "$cipher_hex"
}

fetch_page_info() {
    portal_base="$1"
    qs_single_enc="$2"
    cookie_jar="$3"
    curl -sS --noproxy '*' -X POST \
         -H "Accept: */*" \
         -H "Content-Type: $CONTENT_TYPE" \
         -H "User-Agent: $USER_AGENT" \
         -b "$cookie_jar" -c "$cookie_jar" \
         --connect-timeout 6 --max-time 12 \
         -d "queryString=$qs_single_enc" \
         "${portal_base}eportal/InterFace.do?method=pageInfo" 2>/dev/null
}

do_login_once() {
    cookie_jar="$WORK_DIR/cookies.txt"
    : > "$cookie_jar"

    final_url="$(discover_login_url "$cookie_jar")"
    disc_rc=$?
    if [ "$disc_rc" -eq 2 ]; then
        log_msg "INFO" "Portal reports already online (no redirect to login page)"
        return 2
    fi
    if [ -z "$final_url" ]; then
        log_msg "WARN" "Could not discover ePortal redirect URL (see Probe diagnostics above)"
        return 1
    fi

    case "$final_url" in
        *userIndex=*)
            log_msg "INFO" "Portal indicates already logged in"
            return 0
            ;;
    esac

    portal_origin="$(printf '%s\n' "$final_url" | sed 's#^\(https\{0,1\}://[^/]*\).*#\1#')/"
    # SCU netportal.scu.edu.cn forces HTTP->HTTPS 302 on POST (pageInfo & login).
    # Upgrade http://netportal.scu.edu.cn/ to https:// immediately (and match Referer).
    case "$portal_origin" in
        http://netportal.scu.edu.cn/*)
            portal_origin="https://netportal.scu.edu.cn/"
            final_url="https://${final_url#http://}"
            ;;
    esac

    qs_raw="$(printf '%s\n' "$final_url" | sed 's/^[^?]*?//')"
    mac_val="$(printf '%s\n' "$qs_raw" | grep -oE 'mac=[^&]*' | head -n 1 | sed 's/^mac=//')"
    [ -z "$mac_val" ] && mac_val="111111111"

    qs_single="$(url_encode_once "$qs_raw")"
    qs_double="$(url_encode_once "$qs_single")"

    page_info="$(fetch_page_info "$portal_origin" "$qs_single" "$cookie_jar")"
    pw_encrypt="$(json_get_str "$page_info" "passwordEncrypt")"
    if [ -z "$pw_encrypt" ] && [ "$portal_origin" != "$PORTAL_URL" ]; then
        log_msg "WARN" "pageInfo from $portal_origin missing passwordEncrypt; retrying with $PORTAL_URL"
        portal_origin="$PORTAL_URL"
        page_info="$(fetch_page_info "$portal_origin" "$qs_single" "$cookie_jar")"
        pw_encrypt="$(json_get_str "$page_info" "passwordEncrypt")"
    fi

    pub_mod="$(json_get_str "$page_info" "publicKeyModulus")"
    pub_exp="$(json_get_str "$page_info" "publicKeyExponent")"

    if [ "$pw_encrypt" = "true" ] && [ -n "$pub_mod" ] && [ -n "$pub_exp" ]; then
        enc_pw="$(rsa_encrypt_password "${PASSWORD}>${mac_val}" "$pub_mod" "$pub_exp")"
        if [ -z "$enc_pw" ]; then
            log_msg "ERROR" "RSA encryption failed"
            return 1
        fi
        post_pw="$enc_pw"
        post_enc_flag="true"
    elif [ "$pw_encrypt" = "false" ]; then
        post_pw="$(url_encode_once "$PASSWORD")"
        post_enc_flag="false"
    else
        pi_snip="$(sanitize_diag "$page_info")"
        log_msg "ERROR" "Invalid pageInfo from $portal_origin (refusing plaintext fallback): $pi_snip"
        return 1
    fi

    service_code="$(get_service_double_encoded)"
    login_url="${portal_origin}eportal/InterFace.do?method=login"

    post_data="userId=$(url_encode_once "$USERID")&password=${post_pw}&service=${service_code}&queryString=${qs_double}&operatorPwd=&operatorUserId=&validcode=&passwordEncrypt=${post_enc_flag}"

    resp_hdr="$WORK_DIR/login_hdr.txt"
    resp_file="$WORK_DIR/login_resp.txt"
    : > "$resp_hdr"; : > "$resp_file"
    http_code="$(curl -sS --noproxy '*' -D "$resp_hdr" -w '%{http_code}' -o "$resp_file" -X POST \
        -H "Accept: */*" \
        -H "Content-Type: $CONTENT_TYPE" \
        -H "User-Agent: $USER_AGENT" \
        -H "Origin: ${portal_origin%/}" \
        -H "Referer: $final_url" \
        -b "$cookie_jar" -c "$cookie_jar" \
        --connect-timeout 8 --max-time 15 \
        --data-raw "$post_data" \
        "$login_url" 2>/dev/null)"

    resp_body="$(cat "$resp_file" 2>/dev/null | tr '\r\n' ' ' | cut -c1-240)"
    result_val="$(json_get_str "$resp_body" "result")"
    msg_val="$(json_get_str "$resp_body" "message")"

    if [ "$result_val" = "success" ]; then
        log_msg "INFO" "Login succeeded (portal=$portal_origin service=$SERVICE encrypt=$post_enc_flag http=$http_code)"
        return 0
    fi

    loc_hdr="$(sed -n 's/^[Ll][Oo][Cc][Aa][Tt][Ii][Oo][Nn]:[[:space:]]*//p' "$resp_hdr" | head -n 1 | tr -d '\r\n')"
    loc_safe=""
    [ -n "$loc_hdr" ] && loc_safe=" loc=$(sanitize_diag "$loc_hdr")"
    body_safe=""
    [ -z "$result_val" ] && [ -z "$msg_val" ] && [ -n "$resp_body" ] && body_safe=" body=$(sanitize_diag "$resp_body")"

    log_msg "ERROR" "Login failed (portal=$portal_origin service=$SERVICE encrypt=$post_enc_flag http=$http_code result=${result_val:-unknown} msg=${msg_val:-empty}${loc_safe}${body_safe})"
    return 1
}

run_check() {
    load_config
    init_work_dir
    if check_online; then
        log_msg "INFO" "Check: ONLINE (targets=$PING_HOSTS)"
    else
        log_msg "WARN" "Check: OFFLINE (targets=$PING_HOSTS)"
    fi
    cookie_jar="$WORK_DIR/check_cookies.txt"
    : > "$cookie_jar"
    pi="$(fetch_page_info "$PORTAL_URL" "" "$cookie_jar")"
    pw_enc="$(json_get_str "$pi" "passwordEncrypt")"
    pub_exp="$(json_get_str "$pi" "publicKeyExponent")"
    pub_mod="$(json_get_str "$pi" "publicKeyModulus")"
    log_msg "INFO" "Check: pageInfo portal=$PORTAL_URL passwordEncrypt=${pw_enc:-missing} pubExp=${pub_exp:-missing} pubModLen=${#pub_mod} service=$SERVICE serviceEncoded=$(get_service_double_encoded)"
}

run_selftest_rsa() {
    load_config
    init_work_dir
    cookie_jar="$WORK_DIR/test_cookies.txt"
    : > "$cookie_jar"
    pi="$(fetch_page_info "$PORTAL_URL" "" "$cookie_jar")"
    pub_mod="$(json_get_str "$pi" "publicKeyModulus")"
    pub_exp="$(json_get_str "$pi" "publicKeyExponent")"
    [ -n "$pub_mod" ] && [ -n "$pub_exp" ] || { log_msg "ERROR" "Failed to fetch RSA pubkey"; exit 1; }
    out="$(rsa_encrypt_password "${PASSWORD}>testmac123456" "$pub_mod" "$pub_exp")"
    [ "${#out}" -eq "${#pub_mod}" ] || { log_msg "ERROR" "RSA length mismatch (${#out} vs ${#pub_mod})"; exit 1; }
    log_msg "INFO" "RSA selftest OK (cipher_hex_len=${#out})"
}

run_daemon() {
    load_config
    init_work_dir
    log_msg "INFO" "Started scunet-login daemon (main=$MAIN_URL portal=$PORTAL_URL service=$SERVICE ping=$PING_HOSTS)"
    fail_count=0
    attempt=0
    while true; do
        if check_online; then
            fail_count=0
            attempt=0
            now="$(date +%s)"
            if [ "$LAST_HEALTHY_LOG_TIME" -eq 0 ] || [ $((now - LAST_HEALTHY_LOG_TIME)) -ge "$HEALTHY_LOG_INTERVAL" ]; then
                LAST_HEALTHY_LOG_TIME="$now"
                log_msg "INFO" "Online OK"
            fi
            sleep "$CHECK_INTERVAL"
        else
            LAST_HEALTHY_LOG_TIME=0
            attempt=$((attempt + 1))
            if [ "$MAX_ATTEMPTS_ALLOWED" -gt 0 ] && [ "$attempt" -gt "$MAX_ATTEMPTS_ALLOWED" ]; then
                log_msg "ERROR" "Max attempts ($MAX_ATTEMPTS_ALLOWED) reached; sleeping 60s"
                sleep 60
                attempt=0
                continue
            fi
            log_msg "WARN" "Offline detected; running dynamic login (attempt=$attempt)"
            if do_login_once; then
                fail_count=0
                sleep 3
            else
                fail_count=$((fail_count + 1))
                case "$fail_count" in
                    1) delay=5 ;;
                    2) delay=15 ;;
                    3) delay=30 ;;
                    *) delay=60 ;;
                esac
                log_msg "WARN" "Retrying in ${delay}s (fail_count=$fail_count)"
                sleep "$delay"
            fi
        fi
    done
}

case "${1:-daemon}" in
    --check) run_check ;;
    --test-rsa) run_selftest_rsa ;;
    --once) load_config; init_work_dir; do_login_once ;;
    daemon|"") run_daemon ;;
    *) printf 'Usage: %s [daemon|--check|--test-rsa|--once]\n' "$0" >&2; exit 2 ;;
esac

