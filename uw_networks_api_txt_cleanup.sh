#!/bin/bash
set -euo pipefail

# UW Networks API can use Bearer Tokens
# UW Networks API Tokens are Per-Contact Group. You'll need to create separate tokens for each group you need to manipulate.
# UW Networks Contact Groups: https://networks.uw.edu/networks/contact/groups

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

########### LOAD COMMON FUNCTIONS ##############
if [[ ! -f /etc/letsencrypt/scripts/uw_networks_api_common.sh ]]; then
    echo "Common function file not found: /etc/letsencrypt/scripts/uw_networks_api_common.sh" >&2
	exit 1
fi
. /etc/letsencrypt/scripts/uw_networks_api_common.sh

# Check that the previously created temp files are present, and load their data into variables.
if [[ ! -f /tmp/CERTBOT_$CERTBOT_IDENTIFIER/RECORD_ID ]]; then
    echo "Unable to locate RECORD_ID at /tmp/CERTBOT_$CERTBOT_IDENTIFIER/RECORD_ID"
    exit 1
fi
if [[ -f /tmp/CERTBOT_$CERTBOT_IDENTIFIER/RECORD_ID ]]; then
    RECORD_ID=$(cat /tmp/CERTBOT_$CERTBOT_IDENTIFIER/RECORD_ID)
    rm -f /tmp/CERTBOT_$CERTBOT_IDENTIFIER/RECORD_ID
fi

# The API URL needs the FQDN included in the URL (I don't know why, that's just the way they designed it)
# so we merge in the full $CERTBOT_IDENTIFIER into the URL. I'm also including the URL Params setting, though
# for TXT records, there is nothing related to update (this would be relevant for A->PTR or AAAA->PTR records).
# Further, for removing the previously-created TXT record, the API simply includes the RECORD_ID in the URL.
API_URL="https://api.networks.uw.edu/v1/dns/fqdns/$CERTBOT_IDENTIFIER/records/$RECORD_ID?update_related=true"
SUBDOMAIN=$(get_group_domain "$CERTBOT_IDENTIFIER")
TOKEN=$(load_token "$SUBDOMAIN")

########## FUNCTIONS ###########

# Function to validate the JSON return from the UW Networks API.
# Expects HTTP response code and body text from response.
# Ensures that the previously created TXT record was successfully deleted.
function validate_delete_response {
    local http_code="$1"
	local body="$2"
	
	if [[ "$http_code" != "200" ]]; then
	    echo "HTTP $http_code (expected 200)" >&2
		echo "$body" >&2
		return 1
	fi
	# Sample successful JSON response on deletion of a record from the UW API
	# {
	  # "infos": [],
	  # "result": "deleted",
	  # "warnings": []
	# }
	
	# Verify body JSON contains "result": "deleted" (only present on success)
	if ! echo "$body" | jq -e '.result' == "deleted" > /dev/null 2>&1; then
	    echo "API reported non-success response: $body" >&2
		return 1
	fi
	return 0
}

if [ -n "${RECORD_ID}" ]; then
    response=$(curl -sS -w "\n%{http_code}" \
        -X DELETE "$API_URL" \
        -H "accept: application/json" \
        -H "Authorization: Bearer $TOKEN")
        
    # Extract body and status code
    http_code="${response##*$'\n'}"
    body="${response%$'\n'*}"
fi

validate_delete_response "$http_code" "$body" || exit 1

exit 0
# vim: set tabstop=4 shiftwidth=4 expandtab number :
