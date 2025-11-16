#!/usr/bin/env bash

ROOT_PATH="/root/packages"

source "${ROOT_PATH}/.env"

for arg in "$@"; do
    DOMAIN="${arg#http://}"
    DOMAIN="${DOMAIN#https://}"
    DOMAIN="${DOMAIN#www.}"
    DOMAIN="${DOMAIN%%/*}"

    ACCOUNT=$(whmapi1 --output=json domainuserdata domain="$DOMAIN")
    USER=$(jq -r '.data.userdata.user // empty' <<<"$ACCOUNT")

    # if a user is found, add it to the array; 
    # otherwise, add the domain so we can fail with built-in error messages
    SITES+=( "${USER:-$DOMAIN}" )
done

#SITES=(
    #"dunnavan"
    #"peppersofkeywest"
    #"fakesite"
#)

THEMES="${ROOT_PATH}/themes"
PLUGINS="${ROOT_PATH}/plugins"
FILES="${ROOT_PATH}/files"
SETTINGS="${ROOT_PATH}/settings"

IMPREZA="${THEMES}/Impreza.8.40.1.zip"

JSCOMPOSER="${PLUGINS}/js_composer.8.7.1.zip"
USCORE="${PLUGINS}/us-core.8.40.1.zip"
LSCACHE="${PLUGINS}/litespeed-cache.7.6.2.zip"
ACFPRO="${PLUGINS}/advanced-custom-fields-pro.zip"
WORKER="${PLUGINS}/worker.4.9.25.zip"
CLEANTALK="${PLUGINS}/cleantalk-spam-protect.6.67.zip"
SEOPRESSPRO="${PLUGINS}/wp-seopress-pro-9-3-0-4.zip"

GEN_FUNCS="${FILES}/general-functions.php"

LS_SETTINGS="${SETTINGS}/litespeed.txt"

RUN_CORE_UPDATE=true
RUN_THEME_UPDATE=true
RUN_PLUGIN_UPDATE=true

DEFAULT_THEMES=(
    "twentytwenty"
    "twentytwentyone"
    "twentytwentytwo"
    "twentytwentythree"
    "twentytwentyfour"
    "twentytwentyfive"
)

CYAN="\033[1;34m"
YELLOW="\033[1;33m"
GREEN="\033[1;32m"
RED="\033[1;31m"
RESET="\033[0m"

PROCESSED_SITES=()
PROCESSED_STATUS=()
PROCESSED_ERRORS=()

wp_run() {
    local site_path="$1"
    shift
    wp "$@" --path="$site_path" --allow-root
}

delete_default_themes() {
    local site_path="$1"
    local active_theme_slug
    active_theme_slug="$(wp_run "$site_path" theme list --status=active --field=stylesheet 2>/dev/null || true)"
    for theme in "${DEFAULT_THEMES[@]}"; do
        if wp_run "$site_path" theme is-installed "$theme" >/dev/null 2>&1; then
            if [ "$theme" = "$active_theme_slug" ]; then
                echo -e "${RED}! NOT DELETING as theme is active: ${theme}${RESET}"
            else
                echo "└ Deleting default theme: ${theme}"
                wp_run "$site_path" theme delete "$theme" || echo -e " └ ${RED}! Failed to delete theme: ${theme}${RESET}"
            fi
        fi
    done
}

if ! command -v wp >/dev/null 2>&1; then
    echo -e "${RED}wp-cli not found in PATH${RESET}"
    exit 1
fi

total_sites=${#SITES[@]}
current_site=0

for DIRNAME in "${SITES[@]}"; do
    ((current_site++))
    SITE_PATH="${BASE_PATH}/${DIRNAME}/${BASE_PATH_SUFFIX}"

    # Skip comments or empty lines in SITES
    [ -z "$DIRNAME" ] && continue

    total_blocks=20
    progress_blocks=$(( (current_site * total_blocks) / total_sites ))
    remaining_blocks=$((total_blocks - progress_blocks))
    filled=$(printf '█%.0s' $(seq 1 $progress_blocks))
    empty=$(printf '░%.0s' $(seq 1 $remaining_blocks))
    progress_bar="${filled}${empty}"

    echo 
    echo -e "${CYAN}Current Progress: ${progress_bar} [ ${current_site} / ${total_sites} ]${RESET}"
    echo
    echo -e "${YELLOW}Now Processing: ${DIRNAME}${RESET} (${SITE_PATH})"
    echo  

    if [ ! -d "$SITE_PATH" ] || [ ! -f "$SITE_PATH/wp-config.php" ]; then
        echo -e " └ ${YELLOW}! Skipping: Not a valid WordPress install${RESET}"

        PROCESSED_SITES+=("$DIRNAME")
        PROCESSED_STATUS+=("SKIPPED")
        PROCESSED_ERRORS+=("Not a valid WordPress install")

        continue
    fi

    if ! wp_run "$SITE_PATH" core is-installed >/dev/null 2>&1; then
        echo -e " └ ${YELLOW}! Skipping: core not installed${RESET}"

        PROCESSED_SITES+=("$DIRNAME")
        PROCESSED_STATUS+=("SKIPPED")
        PROCESSED_ERRORS+=("Core not installed")

        continue
    fi

    URL="$(wp_run "$SITE_PATH" option get siteurl 2>/dev/null || wp_run "$SITE_PATH" option get home 2>/dev/null || true)"
    [ -z "$URL" ] && URL="$SITE_PATH"
    echo -e "${GREEN}${URL}${RESET}"

    site_errors=()

    if [ "$RUN_CORE_UPDATE" = true ]; then
        echo " └ Updating core..."
        if ! wp_run "$SITE_PATH" core update; then
            echo -e " └ ${RED}! Core update failed, skipping further actions for this site${RESET}"
            site_errors+=("Core update failed")
            PROCESSED_SITES+=("$URL")
            PROCESSED_STATUS+=("ERROR")
            PROCESSED_ERRORS+=("$(IFS='; ' echo "${site_errors[*]}")")
            continue
        fi
        wp_run "$SITE_PATH" core update-db || true
    fi

    echo "└ Cleaning default themes..."
    delete_default_themes "$SITE_PATH"

    if wp_run "$SITE_PATH" theme is-installed "Impreza" >/dev/null 2>&1; then
        echo "└ Impreza detected. Updating from ZIPs..."

        if [ -f "$IMPREZA" ]; then
            if ! wp_run "$SITE_PATH" theme install "$IMPREZA" --force; then
                echo -e " └ ${RED}! Impreza install failed${RESET}"
                site_errors+=("Impreza install failed")
            fi
        else
            echo -e " └ ${RED}! Impreza ZIP missing${RESET}"
            site_errors+=("Impreza ZIP missing")
        fi

        if [ -f "$JSCOMPOSER" ]; then
            if ! wp_run "$SITE_PATH" plugin install "$JSCOMPOSER" --force; then
                echo -e " └ ${RED}! js_composer install failed${RESET}"
                site_errors+=("js_composer install failed")
            fi
        else
            echo -e " └ ${RED}! js_composer ZIP missing${RESET}"
            site_errors+=("js_composer ZIP missing")
        fi

        if [ -f "$USCORE" ]; then
            if ! wp_run "$SITE_PATH" plugin install "$USCORE" --force; then
                echo -e " └ ${RED}! us-core install failed${RESET}"
                site_errors+=("us-core install failed")
            fi
        else
            echo -e " └ ${RED}! us-core ZIP missing${RESET}"
            site_errors+=("us-core ZIP missing")
        fi
    else
        if [ "$RUN_THEME_UPDATE" = true ]; then
            echo "└ Updating all themes (non-Impreza site)..."
            if ! wp_run "$SITE_PATH" theme update --all; then
                echo -e " └ ${RED}! Theme updates failed${RESET}"
                site_errors+=("Theme updates failed")
            fi
        fi
    fi

    if wp_run "$SITE_PATH" plugin is-installed "wp-rocket" >/dev/null 2>&1; then
        echo "└ Removing WP Rocket..."
        wp_run "$SITE_PATH" plugin deactivate "wp-rocket" || true
        if ! wp_run "$SITE_PATH" plugin delete "wp-rocket"; then
            echo -e " └ ${RED}! Failed to delete wp-rocket${RESET}"
            site_errors+=("Failed to delete wp-rocket")
        fi
    fi

    if [ -f "$LSCACHE" ]; then
        if wp_run "$SITE_PATH" plugin is-installed "litespeed-cache" >/dev/null 2>&1; then
            echo "└ Updating LiteSpeed Cache..."
            if ! wp_run "$SITE_PATH" plugin install "$LSCACHE" --force; then
                echo -e " └ ${RED}! LSCache update failed${RESET}"
                site_errors+=("LSCache update failed")
            fi
            wp_run "$SITE_PATH" plugin activate "litespeed-cache" || true
            wp_run "$SITE_PATH" litespeed-purge all || true
        else
            echo "└ Installing LiteSpeed Cache..."
            if wp_run "$SITE_PATH" plugin install "$LSCACHE" --force --activate; then
                if [ -f "$LS_SETTINGS" ]; then
                    echo " └ Importing LiteSpeed settings..."
                    wp_run "$SITE_PATH" litespeed-option import "$LS_SETTINGS" || echo -e " └ ${RED}! LSCache settings import failed${RESET}"
                else
                    echo -e " └ ${RED}! LSCache settings file not found${RESET}"
                fi
                wp_run "$SITE_PATH" litespeed-purge all || true
            else
                echo -e " └ ${RED}! LSCache install failed${RESET}"
                site_errors+=("LSCache install failed")
            fi
        fi
    fi

    if [ -f "$ACFPRO" ] && wp_run "$SITE_PATH" plugin is-installed "advanced-custom-fields-pro" >/dev/null 2>&1; then
        echo "└ Updating ACF Pro..."
        if ! wp_run "$SITE_PATH" plugin install "$ACFPRO" --force; then
            echo -e " └ ${RED}! ACF Pro install failed${RESET}"
            site_errors+=("ACF Pro install failed")
        fi
    fi

    if wp_run "$SITE_PATH" plugin is-installed "wp-seopress" >/dev/null 2>&1; then
        echo "└ Updating SEOPress..."
        if ! wp_run "$SITE_PATH" plugin update "wp-seopress"; then
            echo -e " └ ${RED}! SEOPress update failed${RESET}"
            site_errors+=("SEOPress update failed")
        fi

        if [ -f "$SEOPRESSPRO" ] && wp_run "$SITE_PATH" plugin is-installed "wp-seopress-pro" >/dev/null 2>&1; then
            echo "└ Updating SEOPress Pro..."
            if ! wp_run "$SITE_PATH" plugin install "$SEOPRESSPRO" --force; then
                echo -e " └ ${RED}! SEOPress Pro install failed${RESET}"
                site_errors+=("SEOPress Pro install failed")
            fi
        fi
    fi

    if [ -f "$WORKER" ]; then
        echo "└ Ensuring ManageWP Worker active..."
        if ! wp_run "$SITE_PATH" plugin install "$WORKER" --force --activate; then
            echo -e " └ ${RED}! ManageWP Worker install failed${RESET}"
            site_errors+=("ManageWP Worker install failed")
        fi
    fi

    # the following links are helpful with cleantalk
    # https://cleantalk.org/help/get-api-key
    # https://cleantalk.org/help/wp-cli
    if [ -f "$CLEANTALK" ]; then
        if ! wp_run "$SITE_PATH" plugin is-installed "cleantalk-spam-protect" >/dev/null 2>&1; then
            echo "└ Installing CleanTalk..."
            if ! wp_run "$SITE_PATH" plugin install "$CLEANTALK" --force --activate; then
                echo -e " └ ${RED}! CleanTalk install failed${RESET}"
                site_errors+=("CleanTalk install failed")
            fi
            if wp_run "$SITE_PATH" plugin is-active "cleantalk-spam-protect" >/dev/null 2>&1; then
                if [ -z "$CLEANTALK_API_KEY" ]; then
                    echo -e " └ ${RED}! CLEANTALK_API_KEY is not set; skipping CleanTalk configuration${RESET}"
                    site_errors+=("CLEANTALK_API_KEY missing; CleanTalk config skipped")
                else
                    echo "└ Configuring CleanTalk via WP-CLI..."

                    ct_url="$(wp_run "$SITE_PATH" option get siteurl 2>/dev/null || echo "")"
                    ct_domain="${ct_url#http://}"
                    ct_domain="${ct_domain#https://}"
                    ct_domain="${ct_domain%%/*}"

                    if ! wp_run "$SITE_PATH" cleantalk create --token="$CLEANTALK_API_KEY" --domain="$ct_domain" --email="$CLEANTALK_EMAIL"; then
                        echo -e " └ ${RED}! CleanTalk create failed${RESET}"
                        site_errors+=("CleanTalk create failed")
                    fi

                    if ! wp_run "$SITE_PATH" cleantalk template set --id=3108; then
                        echo -e " └ ${RED}! CleanTalk template set failed${RESET}"
                        site_errors+=("CleanTalk template set failed")
                    fi
                fi
            else
                echo -e " └ ${RED}! CleanTalk plugin is not active; skipping WP-CLI config${RESET}"
                site_errors+=("CleanTalk not active; CLI config skipped")
            fi
        fi
    fi

    if [ "$RUN_PLUGIN_UPDATE" = true ]; then
        echo "└ Running wp plugin update --all ..."
        if ! wp_run "$SITE_PATH" plugin update --all; then
            echo -e " └ ${RED}! Some plugin updates failed (may require new licences)${RESET}"
            site_errors+=("Some plugin updates failed (may require new licences)")
        fi
    fi

    CURRENT_GEN_FUNCS="${SITE_PATH}/wp-content/themes/Impreza-child/inc/general-functions.php"
    if [ -f "$CURRENT_GEN_FUNCS" ]; then
        echo "└ Found Impreza-child general-functions.php; removing maintenance bypass"
        cp "$GEN_FUNCS" "$CURRENT_GEN_FUNCS"
    else
        echo "└ No Impreza-child general-functions.php found"
    fi

    echo "└ Updating directory owners and permissions"
    find "$SITE_PATH" -mindepth 1 -type d -exec chown "$DIRNAME:$DIRNAME" {} + -exec chmod 755 {} +

    echo "└ Updating file owners and permissions"
    find "$SITE_PATH" -type f -exec chown "$DIRNAME:$DIRNAME" {} + -exec chmod 644 {} +

    # only used to test error messages
    #site_errors+=("Simulated test error for visual check")
    
    echo
    if [ "${#site_errors[@]}" -eq 0 ]; then
        echo -e "${GREEN}COMPLETED: ${URL}${RESET}"
    else
        echo -e "${RED}SITE HAS ERRORS: ${URL}${RESET} - See summary for complete list of errors."
    fi
    
    echo
    echo "------------------------------------------------------------"
    echo

    PROCESSED_SITES+=("$URL")
    if [ "${#site_errors[@]}" -eq 0 ]; then
        PROCESSED_STATUS+=("OK")
        PROCESSED_ERRORS+=("")
    else
        PROCESSED_STATUS+=("ERROR")
        PROCESSED_ERRORS+=("$(IFS='; ' echo "${site_errors[*]}")")
    fi
done

echo
echo -e "┌ ${YELLOW}SUMMARY${RESET} ┐"

max_site_len=4    # "SITE"
max_status_len=6  # "STATUS"
max_error_len=6   # "ERRORS"

for i in "${!PROCESSED_SITES[@]}"; do
    site="${PROCESSED_SITES[$i]}"
    status="${PROCESSED_STATUS[$i]}"
    errors="${PROCESSED_ERRORS[$i]}"

    [ "${#site}" -gt "$max_site_len" ] && max_site_len="${#site}"
    [ "${#status}" -gt "$max_status_len" ] && max_status_len="${#status}"
    [ "${#errors}" -gt "$max_error_len" ] && max_error_len="${#errors}"
done

[ "$max_site_len" -lt 15 ] && max_site_len=15
[ "$max_status_len" -lt 6 ] && max_status_len=6
[ "$max_error_len" -lt 10 ] && max_error_len=10

MAX_TOTAL_WIDTH=120

natural_total_width=$((10 + max_site_len + max_status_len + max_error_len))

if [ "$natural_total_width" -le "$MAX_TOTAL_WIDTH" ]; then
    total_width="$natural_total_width"
    error_col_width="$max_error_len"
else
    # shrink error column to fit within MAX_TOTAL_WIDTH
    error_col_width=$((MAX_TOTAL_WIDTH - 10 - max_site_len - max_status_len))
    [ "$error_col_width" -lt 10 ] && error_col_width=10
    total_width=$((10 + max_site_len + max_status_len + error_col_width))
fi

summary_line_top() {
    printf "┌"
    printf '─%.0s' $(seq 1 $((total_width - 2)))
    printf "┐\n"
}
summary_line_sep() {
    printf "├"
    printf '─%.0s' $(seq 1 $((total_width - 2)))
    printf "┤\n"
}
summary_line_bottom() {
    printf "└"
    printf '─%.0s' $(seq 1 $((total_width - 2)))
    printf "┘\n"
}

wrap_text() {
    local text="$1"
    local width="$2"

    if [ -z "$text" ]; then
        echo ""
        return
    fi
    echo "$text" | fold -s -w "$width"
}

summary_line_top
printf "│ %-*s │ %-*s │ %-*s │\n" \
    "$max_site_len" "SITE" \
    "$max_status_len" "STATUS" \
    "$error_col_width" "ERRORS"
summary_line_sep

for i in "${!PROCESSED_SITES[@]}"; do
    site="${PROCESSED_SITES[$i]}"
    status="${PROCESSED_STATUS[$i]}"
    errors="${PROCESSED_ERRORS[$i]}"

    # wrap error column text to error_col_width
    mapfile -t error_lines < <(wrap_text "$errors" "$error_col_width")

    [ "${#error_lines[@]}" -eq 0 ] && error_lines=("")

    for j in "${!error_lines[@]}"; do
        line="${error_lines[$j]}"

        if [ "$j" -eq 0 ]; then
            if [ "$status" = "OK" ]; then
                color="$GREEN"
            elif [ "$status" = "ERROR" ]; then
                color="$RED"
            elif [ "$status" = "SKIPPED" ] || [ "$status" = "SKIP" ]; then
                color="$YELLOW"
            else
                color="$RESET"
            fi

            printf "│ %-*s │ ${color}%-*s${RESET} │ %-*s │\n" \
                "$max_site_len" "$site" \
                "$max_status_len" "$status" \
                "$error_col_width" "$line"
        else
            # wrapped error lines: no site/status, just continuation of ERRORS column
            printf "│ %-*s │ %-*s │ %-*s │\n" \
                "$max_site_len" "" \
                "$max_status_len" "" \
                "$error_col_width" "$line"
        fi
    done
done

summary_line_bottom
echo
echo
echo