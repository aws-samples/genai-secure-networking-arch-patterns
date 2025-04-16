#!/bin/bash

source ./setenv.sh

# Get Client ID from Hub Stack output
client_id=$(aws cloudformation describe-stacks \
    --stack-name "$HUB_STACK_NAME" \
    --profile "$HUB_PROFILE" \
    --query "Stacks[0].Outputs[?OutputKey=='UserPoolClientId'].OutputValue" \
    --output text)

if [ -z "$client_id" ]; then
    echo "Error: Could not retrieve Client ID from Hub Stack"
    exit 1
fi

# Get SSM Session Manager URL from Spoke Stack
ssm_url=$(aws cloudformation describe-stacks \
    --stack-name "$SPOKE_STACK_NAME" \
    --profile "$SPOKE_PROFILE" \
    --query "Stacks[0].Outputs[?OutputKey=='SSMSessionManagerURL'].OutputValue" \
    --output text)

if [ -z "$ssm_url" ]; then
    echo "Error: Could not retrieve SSM Session Manager URL from Spoke Stack"
    exit 1
fi

# # Prompt user for credentials
# read -p "Enter Username: " username
# read -sp "Enter Password: " password
# echo # Add newline after password input

username="penmen+blog2+t2@amazon.com"
password="Welcome1234#"


# Get ID Token from Cognito
id_token=$(curl --location 'https://cognito-idp.us-east-1.amazonaws.com/' \
--header 'X-Amz-Target: AWSCognitoIdentityProviderService.InitiateAuth' \
--header 'Content-Type: application/x-amz-json-1.1' \
--data-raw "{
    \"AuthFlow\": \"USER_PASSWORD_AUTH\",
    \"ClientId\": \"$client_id\",
    \"AuthParameters\": {
        \"USERNAME\": \"$username\",
        \"PASSWORD\": \"$password\"
    }
}" | jq -r '.AuthenticationResult.IdToken')

if [ -z "$id_token" ]; then
    echo "Error: Failed to obtain ID token"
    exit 1
fi

# Get VPC Endpoint DNS name
endpoint_id=$(aws ec2 describe-vpc-endpoints \
    --filters "Name=tag:Name,Values=spoke-resource-vpc-endpoint" \
    --profile "$SPOKE_PROFILE" \
    --query 'VpcEndpoints[0].VpcEndpointId' \
    --output text)

if [ -z "$endpoint_id" ]; then
    echo "Error: Could not find VPC endpoint"
    exit 1
fi

vpce_dns=$(aws ec2 describe-vpc-endpoint-associations \
    --vpc-endpoint-ids "$endpoint_id" \
    --profile "$SPOKE_PROFILE" \
    --query "VpcEndpointAssociations[0].DnsEntry.DnsName" \
    --output text)

if [ -z "$vpce_dns" ]; then
    echo "Error: Could not retrieve DNS name for endpoint $endpoint_id"
    exit 1
fi

# Print the export commands and instructions
echo
echo "export ID_TOKEN=\"$id_token\""
echo
echo "export VPCE_DNS=\"$vpce_dns\""
echo
echo "1. Connect to the EC2 instance in the spoke account using SSM Session Manager URL: $ssm_url"
echo "2. Copy the above 2 variables to clipboard and paste into the bash terminal in the EC2 instance."