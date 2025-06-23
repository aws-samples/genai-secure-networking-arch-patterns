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

# Extract and display the client secret
CLIENT_SECRET=$(echo $CLIENT_INFO | jq -r '.UserPoolClient.ClientSecret')
echo "Client Secret: $CLIENT_SECRET"