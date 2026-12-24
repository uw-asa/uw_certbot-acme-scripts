#!/bin/bash
set -euo pipefail

# Common functions that support both the authorization script and cleanup script for interfacing with 
# the UW Networks API.


########## FUNCTIONS ###########
# Function to load a token for the API based on the subdomain portion of the identifier
function load_token {
	if [[ -z "$1" ]]; then
	    echo "You must pass a subdomain string to load_token" >&2
		return 1
	fi
    local identifier="$1"
    # Fallback to a .certbot-tokens file if that's preferred and it wasn't passed as $2 isn't set above
    local token_file="${$2:-$HOME/.certbot-tokens}"
    
    if [[ ! -f "$token_file" ]]; then
        echo "Token file not found: $token_file" >&2
        return 1
    fi
    
    # Match
    local token=$(grep "^${identifier}=" "$token_file" | cut -d= -f2-)
    
    # if no match found, fail
    if [[ -z "$token" ]]; then
        echo "No token found for: $identifier" >&2
        return 1
    fi
    
    echo "$token"
}

# Helper function, gets just the subdomain.domain.tld string from the IDENTIFIER
function get_group_domain {
    if [[ -z "$CERTBOT_IDENTIFIER" ]]; then
        echo "You must pass the CERTBOT_IDENTIFIER parameter to get_group_domain" >&2
        return 1
    fi
    # Need to pull out just the main subdomain from the identifier in order to look up the Token
    # the below section creates an array named "urlparts" with each section of the CERTBOT_IDENTIFIER
    # URL broken apart by periods by setting IFS (Internal Field Separator).
    IFS='.' read -r -a urlparts <<< "$CERTBOT_IDENTIFIER"

    # Finally we return the last 3 elements of the $urlparts using negative indexing on the array
    # as a string. This should always return the "subdomain.washington.edu" or "subdomain.uw.edu" text.
	local subdomain=$(IFS='.' ; echo "${urlparts[*]: -3}")
	
    echo "$subdomain"
}
# vim: set tabstop=4 shiftwidth=4 expandtab number :
