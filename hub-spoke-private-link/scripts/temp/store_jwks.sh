#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the Cognito User Pool ID
USERPOOL_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`UserPoolId`].OutputValue' --output text)

# Get the SSM parameter that will store the cognito public keys that will validate the JSON Web Token
JWKS_SSM_PARAM=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`JWKSSSMParameterName`].OutputValue' --output text)

current_region=$(aws configure get region --profile $HUB_PROFILE)

# Download public keys from Cognito User Pool
echo "Downloading public keys from Cognito User Pool"
curl https://cognito-idp.${current_region}.amazonaws.com/${USERPOOL_ID}/.well-known/jwks.json --output jwks.json


ssm_update_response=$(aws --profile $HUB_PROFILE ssm put-parameter --name $JWKS_SSM_PARAM --value "file://jwks.json" --type "String" --overwrite)

JWKS_PARAM_VALUE=$(aws --profile $HUB_PROFILE ssm get-parameter --name "$JWKS_SSM_PARAM" --query 'Parameter.Value' --output text)

echo "Inserted public keys in $JWKS_SSM_PARAM parameter store"


#----
# #!/bin/bash

# # Get outputs from Hub Stack
# UserPoolId=$(aws cloudformation describe-stacks --stack-name LLMProxyHubResources --query "Stacks[0].Outputs[?OutputKey=='UserPoolId'].OutputValue" --output text)
# JWKSSSMParameterName=$(aws cloudformation describe-stacks --stack-name LLMProxyHubResources --query "Stacks[0].Outputs[?OutputKey=='JWKSSSMParameterName'].OutputValue" --output text)
# AWS_REGION=$(echo "$UserPoolId" | cut -d'_' -f1)

# JWKS_URL="https://cognito-idp.$AWS_REGION.amazonaws.com/$UserPoolId/.well-known/jwks.json"

# jwks_content=$(curl -s "$JWKS_URL")

# aws ssm put-parameter --name $JWKSSSMParameterName --value "$jwks_content" --type "String" --overwrite


