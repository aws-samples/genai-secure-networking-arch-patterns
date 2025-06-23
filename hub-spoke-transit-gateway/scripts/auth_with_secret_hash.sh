#!/bin/bash

# Load environment variables
source ./setenv.sh

# Get the Cognito User Pool ID
USERPOOL_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks \
  --stack-name $HUB_STACK_NAME \
  --query 'Stacks[0].Outputs[?OutputKey==`CognitoUserPoolId`].OutputValue' \
  --output text)

echo "User Pool ID: $USERPOOL_ID"

# Get the client ID
CLIENT_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks \
  --stack-name $HUB_STACK_NAME \
  --query "Stacks[0].Outputs[?OutputKey=='CognitoUserPoolClientId'].OutputValue" \
  --output text)

echo "Client ID: $CLIENT_ID"

# Get client details including the client secret
CLIENT_INFO=$(aws --profile $HUB_PROFILE cognito-idp describe-user-pool-client \
  --user-pool-id $USERPOOL_ID \
  --client-id $CLIENT_ID)

# Extract the client secret
CLIENT_SECRET=$(echo $CLIENT_INFO | jq -r '.UserPoolClient.ClientSecret')
echo "Client Secret: $CLIENT_SECRET"

# Set username and password
USERNAME="tenant1+user@mail.com"
PASSWORD="Welcome1234#"

# Calculate SECRET_HASH
# SECRET_HASH is a Base64-encoded HMAC-SHA256 hash
SECRET_HASH=$(echo -n "${USERNAME}${CLIENT_ID}" | openssl dgst -sha256 -hmac "${CLIENT_SECRET}" -binary | base64)
echo "SECRET_HASH calculated"

# Get ID Token from Cognito
echo "Authenticating with Cognito..."
RESPONSE=$(curl --location 'https://cognito-idp.us-east-1.amazonaws.com/' \
--header 'X-Amz-Target: AWSCognitoIdentityProviderService.InitiateAuth' \
--header 'Content-Type: application/x-amz-json-1.1' \
--data-raw '{
    "AuthFlow": "USER_PASSWORD_AUTH",
    "ClientId": "'"$CLIENT_ID"'",
    "AuthParameters": {
        "USERNAME": "'"$USERNAME"'",
        "PASSWORD": "'"$PASSWORD"'",
        "SECRET_HASH": "'"$SECRET_HASH"'"
    }
}')

echo "Authentication response:"
echo $RESPONSE

# Extract the ID token if authentication was successful
ID_TOKEN=$(echo $RESPONSE | jq -r '.AuthenticationResult.IdToken')

if [ "$ID_TOKEN" != "null" ] && [ -n "$ID_TOKEN" ]; then
    echo "Successfully obtained ID token"
    echo "ID Token: $ID_TOKEN"
else
    echo "Failed to obtain ID token"
fi