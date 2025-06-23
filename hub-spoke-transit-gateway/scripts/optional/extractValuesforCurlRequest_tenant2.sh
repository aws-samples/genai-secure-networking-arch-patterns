#!/bin/bash

source ../setenv.sh

# Get Client ID from Hub Stack output
client_id=$(aws cloudformation describe-stacks \
    --stack-name "$HUB_STACK_NAME" \
    --profile "$HUB_PROFILE" \
    --query "Stacks[0].Outputs[?OutputKey=='CognitoUserPoolClientId'].OutputValue" \
    --output text)

if [ -z "$client_id" ]; then
    echo "Error: Could not retrieve Client ID from Hub Stack"
    exit 1
fi

# Get SSM Session Manager URL from Spoke Stack
ssm_url=$(aws cloudformation describe-stacks \
    --stack-name "$HUB_STACK_NAME" \
    --profile "$HUB_PROFILE" \
    --query "Stacks[0].Outputs[?OutputKey=='SSMSessionManagerURL'].OutputValue" \
    --output text)

if [ -z "$ssm_url" ]; then
    echo "Error: Could not retrieve SSM Session Manager URL from Hub Stack"
    exit 1
fi

# Get ALBDNSName from Spoke Stack
alb_dns=$(aws cloudformation describe-stacks \
    --stack-name "$HUB_STACK_NAME" \
    --profile "$HUB_PROFILE" \
    --query "Stacks[0].Outputs[?OutputKey=='ALBDNSName'].OutputValue" \
    --output text)

if [ -z "$alb_dns" ]; then
    echo "Error: Could not retrieve ALBDNSName from Hub Stack"
    exit 1
fi

# # Prompt user for credentials
read -p "Enter Username: " username
read -sp "Enter Password: " password
echo # Add newline after password input

# Get ID Token from Cognito using USER_SRP_AUTH flow which doesn't require SECRET_HASH
id_token=$(curl --location 'https://cognito-idp.us-east-1.amazonaws.com/' \
--header 'X-Amz-Target: AWSCognitoIdentityProviderService.InitiateAuth' \
--header 'Content-Type: application/x-amz-json-1.1' \
--data-raw '{
    "AuthFlow": "USER_PASSWORD_AUTH",
    "ClientId": "'"$client_id"'",
    "AuthParameters": {
        "USERNAME": "'"$username"'",
        "PASSWORD": "'"$password"'"
    }
}' | jq -r '.AuthenticationResult.IdToken')

if [ -z "$id_token" ]; then
    echo "Error: Failed to obtain ID token"
    exit 1
fi

# Function to get a claim value from JWT token
get_jwt_claim() {
    local token=$1
    local claim=$2
    
    # Split the JWT token into parts and decode the payload (claims)
    local payload=$(echo $token | cut -d '.' -f2)
    # Add padding if needed
    local padded_payload=$(echo $payload | sed 's/-/+/g' | sed 's/_/\//g')
    local padding=$(( 4 - ${#padded_payload} % 4 ))
    if [ $padding -ne 4 ]; then
        padded_payload=$(printf "%s%*s" "$padded_payload" $padding "" | tr ' ' '=')
    fi
    # Decode base64 and extract the specific claim
    echo $padded_payload | base64 -d 2>/dev/null | jq -r ".$claim"
}

# # Show all claims
# echo "Decoding ID token to extract claims..."
# payload=$(echo $id_token | cut -d '.' -f2)
# padded_payload=$(echo $payload | sed 's/-/+/g' | sed 's/_/\//g')
# padding=$(( 4 - ${#padded_payload} % 4 ))
# if [ $padding -ne 4 ]; then
#     padded_payload=$(printf "%s%*s" "$padded_payload" $padding "" | tr ' ' '=')
# fi
# echo $padded_payload | base64 -d 2>/dev/null | jq .

# Get tenant_id
tenant_id=$(get_jwt_claim "$id_token" '"custom:tenant_id"')
# echo "Tenant ID: $tenant_id"

get_dynamodb_attributes() {
    local stack_name=$1
    local profile=$2
    local tenant_id=$3
    
    # Get the DynamoDB table ARN from CloudFormation stack
    local table_arn=$(aws cloudformation describe-stacks \
        --stack-name "$stack_name" \
        --profile "$profile" \
        --query "Stacks[0].Outputs[?OutputKey=='MappingDynamoDBTableArn'].OutputValue" \
        --output text)
    
    # Extract table name from ARN
    local table_name=$(echo $table_arn | awk -F':table/' '{print $2}')
    
    # Query DynamoDB for the item with all attributes
    local item_json=$(aws dynamodb get-item \
        --table-name "$table_name" \
        --key "{\"tenant_id\":{\"S\":\"$tenant_id\"}}" \
        --profile "$profile" \
        --output json)
    
    # Check if item exists
    if [[ $(echo "$item_json" | jq -r 'has("Item")') == "false" ]]; then
        echo "Error: No item found for tenant_id: $tenant_id" >&2
        return 1
    fi
    
    # Extract required attributes
    local llm_uri=$(echo "$item_json" | jq -r '.Item.llm_uri.S // ""')
    #local tenant_bedrock_vpce_dns=$(echo "$item_json" | jq -r '.Item.tenant_bedrock_vpce_dns.S // ""')
    
    # Validate required attributes
    if [[ -z "$llm_uri" ]]; then
        echo "Error: Missing required attributes for tenant_id: $tenant_id" >&2
        return 1
    fi
    
    # Return all attributes as JSON
    echo "$item_json"
}

result=$(get_dynamodb_attributes $HUB_STACK_NAME $HUB_PROFILE $tenant_id)

# Check if the function succeeded
if [ $? -eq 0 ]; then
    # Extract specific attributes
    llm_uri=$(echo "$result" | jq -r '.Item.llm_uri.S')
    #tenant_bedrock_vpce_dns=$(echo "$result" | jq -r '.Item.tenant_bedrock_vpce_dns.S')
    #echo "LLM URI: $llm_uri"
    #echo "Tenant Bedrock VPCE DNS: $tenant_bedrock_vpce_dns"
else
    echo "Failed to retrieve item attributes"
fi

# Print the export commands and instructions
echo
echo "export ID_TOKEN=\"$id_token\""
echo
echo "export ALB_DNS=\"http://$alb_dns/$llm_uri\""
echo
echo "1. Connect to the EC2 instance in the spoke account using SSM Session Manager URL: $ssm_url"
echo "2. Copy the above 2 variables to clipboard and paste into the bash terminal in the EC2 instance."
