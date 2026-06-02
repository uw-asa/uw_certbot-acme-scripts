#!/bin/bash
set -euo pipefail

# Uses the racadm tool from Dell to communicate with the idrac and install certificates
# pulled from Sectigo/ACME.

##### LOCAL SETTINGS #####
IDRAC_CREDENTIALS="/etc/letsencrypt/uw_idrac_auth_creds"
RACADM_BIN="/opt/dell/srvadmin/bin/idracadm7"

# Certbot passes these environment variables to DEPLOY hooks:
# $RENEWED_DOMAINS will contain a space-delimited list of renewed certificate domains 
#    (for example, "example.com www.example.com") (default: None)
# $RENEWED_LINEAGE will point to the config live subdirectory containing the new certificates and keys
#    (for example, "/etc/letsencrypt/live/example.com")

# WARNING: THIS WILL LOCK UP THE DELL R630 IDRAC or earlier - DO NOT USE FOR systems older than R640!

##### Ensure we have the environment variables we need #####
RENEWED_DOMAINS="${RENEWED_DOMAINS:-}"
RENEWED_LINEAGE="${RENEWED_LINEAGE:-}"

if [[ -z "$RENEWED_DOMAINS" ]]; then
    echo "RENEWED_DOMAINS not set - Are you calling this from Certbot?" >&2
    exit 1
fi
if [[ -z "$RENEWED_LINEAGE" ]]; then
    echo "RENEWED_LINEAGE not set - Are you calling this from Certbot?" >&2
    exit 1
fi


########## FUNCTIONS ###########
# Function to load credentials for the iDRAC getting the new certificates
function load_idrac_credentials {
    # Credentials must be listed as "idrac.fully.qualified.domain.name=username:password"
    # One set of credentials per line
    if [[ -z "$1" ]]; then
        echo "You must pass a domain string to the load_idrac_credentials function" >&2
        return 1
    fi	
    if [[ -z "$2" ]]; then
        echo "You must pass a credential file load_idrac_credentials function" >&2
        return 1
    fi
    
    local target_host="$1"
    local cred_file="$2"
    local user="" pass=""
    
    if [[ ! -f "$cred_file" ]]; then
        echo "Credential file not found: $cred_file" >&2
        return 1
    fi
    
    # Match
    local line=$(grep "^${target_host}=" "$cred_file" | head -1)
    
    # if no match found, fail
    if [[ -z "$line" ]]; then
        echo "Error: No credentials found for $target_host" >&2
        return 1
    fi

    # Parse User:Password
    # Remove the hostname prefix
    local creds="${line#*=}"
    user="${creds%%:*}"
    pass="${creds#*:}"

    if [[ -z "$user" || -z "$pass" ]]; then
        echo "Error: Malformed credentials for $target_host" >&2
        return 1
    fi

    # Return credentials via echo
    # We return them as space-separated to avoid issues with special chars in echo
    echo "$user $pass"
}

# Function runs commands against an iDRAC.
# Sets the certificate and private key, then resets the iDRAC
function run_idrac_commands() {
    local host="$1"
    local user="$2"
    local pass="$3"

    # With 'set -e', if any command below fails, the function exits immediately
    # with that command's exit code.

    echo "Running "
    
    # Using remote RACADM commands
    # Upload the certificate key
    $RACADM_BIN -r "$host" -u "$user" -p "$pass" \
        --nocertwarn sslkeyupload -t 1 -f "$RENEWED_LINEAGE"/privkey.pem|| return $?
    
    # Upload the certificate
    $RACADM_BIN -r "$host" -u "$user" -p "$pass" \
        --nocertwarn sslcertupload -t 1 -f "$RENEWED_LINEAGE"/fullchain.pem || return $?

    # Reset the remote iDRAC for the certificate change to take effect
    $RACADM_BIN -r "$host" -u "$user" -p "$pass" \
        --nocertwarn racreset || return $?
    
    echo "All commands completed successfully."
}


#----------------MAIN SCRIPT RUN------------------------------

# Use the given environment variables from Certbot to grab hostname of the target host
# To handle the possibility of a space-separated list of renewed domains, break them into an array.
IFS=' ' read -r -a domain_list <<< "$RENEWED_DOMAINS"

# Assumes that the domains renewed is a single domain, or if there is a list of domains renewed, the iDRAC FQDN will be first.
TARGET_HOST=$(IFS=' ' ; echo "${domain_list[0]}")
TARGET_HOST_IP=$(dig +short "$TARGET_HOST")


# Get credentials
creds=$(load_idrac_credentials "$TARGET_HOST" "$IDRAC_CREDENTIALS") || exit 1

# Split into variables
read -r IDRAC_USER IDRAC_PASS <<< "$creds"

# Run the block
if ! run_idrac_commands "$TARGET_HOST_IP" "$IDRAC_USER" "$IDRAC_PASS"; then
    echo "ERROR: One of the iDRAC commands failed. Check output above." >&2
    unset IDRAC_USER IDRAC_PASS
    exit 1
fi

# Cleanup
unset IDRAC_USER IDRAC_PASS

exit 0
