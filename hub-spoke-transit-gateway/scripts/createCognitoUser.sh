#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Prompt user for credentials
read -p "Enter Username: " username
read -sp "Enter Password: " password
echo # Add newline after password input

USER_EMAIL=$username
PASSWORD=$password
TENANT="tenant1"

# Get Cognito userpool id from Hub Stack
USERPOOL_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`CognitoUserPoolId`].OutputValue' --output text)

echo "Creating user $USER_EMAIL"
aws --profile $HUB_PROFILE cognito-idp admin-create-user --user-pool-id $USERPOOL_ID --username $USER_EMAIL --user-attributes "Name='email',Value=${USER_EMAIL}" "Name='custom:tenant_id',Value=${TENANT}" "Name='email_verified',Value='true'" > /dev/null

echo "Setting password for user $USER_EMAIL"
aws --profile $HUB_PROFILE cognito-idp admin-set-user-password --user-pool-id $USERPOOL_ID --username $USER_EMAIL --password $PASSWORD --permanent

echo "Completed creating user $USER_EMAIL in userpool $USERPOOL_ID"