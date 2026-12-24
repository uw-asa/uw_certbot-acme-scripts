# Certbot Scripts for UW

These scripts are written to be used by the certbot tooling as hooks for requesting, renewing, and optionally deploying certificates to servers within the UW environment. They should be generally applicable to other environments as well - they are fairly simple and the only custom work is around the UW Networks API for the purposes of answering DNS challenges on behalf of other servers.

These scripts should allow a single server to be responsible for keeping and renewing certificates for other serevers and services that cannot renew certificates on their own due to their environment (such as Dell iDRAC controllers).

Using the `--manual` plugin for certbot will mean that certificates *won't* auto-renew **unless** you provide a `--manual-auth-hook` that can handle it automatically, and that's what these scripts seek to accomplish. It's good practice to also cleanup after yourself and not leave the DNS TXT record out there, so use the `--manual-cleanup-hook` as well.

## Script Descriptions

### Networks API

The **uw_networks_api_\*.sh** scripts are designed to be called during certbot certificate requests and renewals as arguments to the `certbot` `--manual-auth-hook` and `--manual-cleanup-hook` parameters. The `_common.sh` script contains common functions that both the auth and cleanup hooks need to run, and are sourced into both scripts at runtime.

### iDRAC Deployment

The **uw_certbot_deploy_idrac.sh** script is passed to `certbot` as an argument to the `--deploy-hook` parameter, and is run upon a successful certificate renewal.

**NOTE:** Dell iDRACs have specific needs for their certificate algorithm and key size - specifically they need RSA/2048 certs. They don't like Elliptic Curve certs. See the examples below.

#### Requirements for iDRAC Deployment

This script uses the Dell `idracadm7` executable to communicate with the target iDRAC controller, which in turn also requires the `openssl-devel` package be installed on the system.

**Warning:** Make sure that your server's iDRAC is supported by the Dell iDRAC Tools for Linux before using `idracadm7` on it. Older hardware may lock up or freeze if it is not supported, or if they do not support these kinds of certificates.

## Script installation

Place script files as below: (create the `/etc/letsencrypt/scripts/` folder first)

```txt
/etc/letsencrypt/scripts/
    uw_certbot_deploy_idrac.sh
    uw_networks_api_auth_txt.sh
    uw_networks_api_common.sh
    uw_networks_api_txt_cleanup.sh
```

Scripts need to be executable (`sudo chmod +x /etc/letsencrypt/scripts/uw_*.sh`), and should be owned by root (`sudo chown root:root /etc/letsencrypt/scripts/uw_*.sh`)

Do not place these particular scripts in `/etc/letsencrypt/renewal-hooks/` directories, as scripts in those locations will be run by **all** certbot renewals, not just as needed. These scripts will be run by the renewal process dictated by the configuration automatically generated in `/etc/letsencrypt/renewal/*.conf`.

### Configuration and Secrets

These scripts rely on a couple files being present on the system running certbot to be able to communicate with the UW Networks API and Dell iDRAC servers. These settings are hard-coded into the scripts, but can be modified as needed. This has been done to try and limit / protect ACME accounts and iDRAC login credentials from existing in the scripts themselves.

These files should both be set to read/write only by the root user (`sudo chown root:root /etc/letsencrypt/uw_*`), and should only be read/write by root and by certbot itself as it runs these scripts (`sudo chmod 600 /etc/letsencrypt/uw_*`).

File locations expected:

```txt
/etc/letsencrypt/
    uw_networks_dns_tokens
    uw_idrac_auth_creds
```

### UW Networks API

The UW Networks API can use Bearer Tokens for authentication. UW Networks API Tokens are Per-Contact Group. You'll need to create separate tokens for each group you need to manipulate.

UW Networks Contact Groups: <https://networks.uw.edu/networks/contact/groups>

The tokens for the API are stored in a plan text file at: `/etc/letsencrypt/uw_networks_dns_tokens`

File structure:

```txt
subdomain.washington.edu=some 32 character HEX string
other_subdomain.uw.edu=some other 32 character HEX string
other_subdomain.washington.edu=same 32 character HEX string as above (remember, this is per contact group in the api)
```

For example: `fake.uw.edu=f9948cd9fb580a391e869fcb939915ff`

This Token file is called by the Auth and Cleanup scripts, and is set in those scripts near the top:

```sh
TOKEN_FILE="/etc/letsencrypt/uw_networks_dns_tokens"
```

### Dell iDRAC Controllers / idracadm7 Username and Passwords

The username and password for running remote commands against iDRAC controllers is stored in a plain text file at: `/etc/letsencrypt/uw_idrac_auth_creds`.

File Structure:

```txt
idrac.fully.qualified.domain.name=username:password
```

For example: `server-idrac.subdomain.washington.edu=adminuser:sup3r$ecretPassw0rd`

The setting to change in the script if you want the credential file to be somewhere else is at the top of the script:

```sh
IDRAC_CREDENTIALS="/etc/letsencrypt/uw_idrac_auth_creds"
```

## Certbot Command Examples

Here are some command examples that use these scripts:

### Create a new certificate for an iDRAC Controller

```sh
# set env variables before if you don't want to paste them directly in to the command below
EABKID=<your EAB KID / Account ID>
EABHMACKEY=<your EAB HMAC Key>
sudo certbot certonly \
    --manual --expand -d server-idrac.subdomain.uw.edu \
    --key-type rsa --rsa-key-size 2048 \ # Settings specifically needed for iDRAC controllers
    --agree-tos --email someaddress@uw.edu \
    --server https://acme-us.certinext.io/v1/directory \ # use the InCommon ACME Server, not letsencrypt certs
    --eab-kid "$EABKID" \ # use environment variables if set, or paste directly into command
    --eab-hmac-key "$EABHMACKEY" \
    --cert-name server-idrac.subdomain.uw.edu \
    --preferred-challenges=dns \ # must be set, as http challenge is the default
    --manual-auth-hook /etc/letsencrypt/scripts/uw_networks_api_auth_txt.sh \
    --manual-cleanup-hook /etc/letsencrypt/scripts/uw_networks_api_txt_cleanup.sh \
    --deploy-hook /etc/letsencrypt/scripts/uw_certbot_deploy_idrac.sh \ # use the deploy hook on success and renewal
    -v # be verbose
```

## Resources

- UW Networks API <https://tools.s.uw.edu/openapi/networks/>

- Certbot Docs
  - Pre and Post Validation Hooks <https://eff-certbot.readthedocs.io/en/stable/using.html#pre-and-post-validation-hooks>
  - Renewal configuration files: <https://eff-certbot.readthedocs.io/en/stable/using.html#renewal-config-file>
  - Deploy Hook environment variables are only listed in the command-line options: <https://eff-certbot.readthedocs.io/en/stable/using.html#certbot-command-line-options>

## Support

File an issue report on this repository.
