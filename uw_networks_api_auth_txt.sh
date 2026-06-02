#!/bin/bash
set -euo pipefail

# UW Networks API can use Bearer Tokens
# UW Networks API Tokens are Per-Contact Group. You'll need to create separate tokens for each group you need to manipulate.
# UW Networks Contact Groups: https://networks.uw.edu/networks/contact/groups

# NOT TESTED:
# - certbot pulling multiple DNS names at once (using Subject Alternative Names)

# Certbot passes these environment variables to our script:
# CERTBOT_IDENTIFIER: The domain or IP address being authenticated
# CERTBOT_VALIDATION: The validation string
# CERTBOT_TOKEN: Resource name part of the HTTP-01 challenge (HTTP-01 only) ((NOT APPLICABLE HERE))
# CERTBOT_REMAINING_CHALLENGES: Number of challenges remaining after the current challenge
# CERTBOT_ALL_IDENTIFIERS: A comma-separated list of all identifiers challenged for the current certificate

##### Local Settings #####
TOKEN_FILE="/etc/letsencrypt/uw_networks_dns_tokens"

##### Ensure we have the environment variables we need #####
CERTBOT_IDENTIFIER="${CERTBOT_IDENTIFIER:-}"
CERTBOT_DOMAIN="${CERTBOT_DOMAIN:-}"
CERTBOT_VALIDATION="${CERTBOT_VALIDATION:-}"

if [[ -z "$CERTBOT_IDENTIFIER" ]]; then
    echo "CERTBOT_IDENTIFIER not set" >&2
    exit 1
fi
if [[ -z "$CERTBOT_VALIDATION" ]]; then
    echo "CERTBOT_VALIDATION not set" >&2
    exit 1
fi

# The API URL needs the FQDN included in the URL (I don't know why, that's just the way they designed it)
# so we merge in the full $CERTBOT_IDENTIFIER into the URL. I'm also including the URL Params setting, though
# for TXT records, there is nothing related to update (this would be relevant for A->PTR or AAAA->PTR records).
API_URL="https://api.networks.uw.edu/v1/dns/fqdns/$CERTBOT_IDENTIFIER/records?update_related=true"


########### LOAD COMMON FUNCTIONS ##############
if [[ ! -f /etc/letsencrypt/scripts/uw_networks_api_common.sh ]]; then
    echo "Common function file not found: /etc/letsencrypt/scripts/uw_networks_api_common.sh" >&2
	exit 1
fi
. /etc/letsencrypt/scripts/uw_networks_api_common.sh

########## FUNCTIONS ###########

# Function to validate the JSON return from the UW Networks API.
# Expects HTTP response code and body text from response.
# On success, also creates information for later cleanup script.
function validate_create_response {
    local http_code="$1"
    local body="$2"

    if [[ "$http_code" != "201" ]]; then
        echo "HTTP $http_code (expected 201)" >&2
        echo "$body" >&2
        return 1
    fi
    
    # Sample successful JSON response, contained in $body
    # {
      # "infos": [],
      # "resource_record": {
        # "id": 3483116,
        # "ttl": 300,
        # "type": "TXT",
        # "value": "TEST VALUE WITH API",
        # "views": [
          # "external",
          # "internal"
        # ]
      # },
      # "warnings": []
    # }
    
    # Verify body JSON contains a resource record (only present on success)
    if ! echo "$body" | jq -e '.resource_record' > /dev/null 2>&1; then
        echo "API reported failure: $body" >&2
        return 1
    fi
    
    local RECORD_ID=$(echo "$body" | jq '.resource_record.id')
    
    # Save info for cleanup
    if [ ! -d /tmp/CERTBOT_$CERTBOT_IDENTIFIER ]; then
            mkdir -m 0700 /tmp/CERTBOT_$CERTBOT_IDENTIFIER
    fi
    echo $RECORD_ID > /tmp/CERTBOT_$CERTBOT_IDENTIFIER/RECORD_ID

    return 0
}

function create_txt_record {
    subdomain_str=$(get_group_domain) || exit 1
    # Use the subdomain..edu text to look up a token from the tokens file to talk with the API.
    TOKEN=$(load_token "$subdomain_str") || exit 1

    # Refer to https://tools.s.uw.edu/openapi/networks/#/default/postRecordForFqdn for specific curl syntax needed.
    # Using curl (recommended for Certbot hooks) 
    # Use $TOKEN and $CERTBOT_VALIDATION in the API call to place the needed TXT record for validation.
    # TTL set to 5 minutes, rather than the default for the subdomain.
    response=$(curl -sS -w "\n%{http_code}" \
        -X POST "$API_URL" \
        -H "accept: application/json" \ 
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        -d "{\"type\": \"TXT\", \"value\": \"$CERTBOT_VALIDATION\", \"views\": [\"internal\", \"external\"], \"ttl\": 300}")

    # Extract body and status code
    http_code="${response##*$'\n'}"
    body="${response%$'\n'*}"

    validate_create_response "$http_code" "$body" || exit 1
    
    return 0
}


if create_txt_record; then
    # Sleep to make sure the change has time to propagate over to DNS
    echo "Sleeping 25 to await DNS propagation before letting Certbot check"
    sleep 25
else
    echo "Something went wrong"
    exit 1
fi

exit 0
# vim: set tabstop=4 shiftwidth=4 expandtab number :
