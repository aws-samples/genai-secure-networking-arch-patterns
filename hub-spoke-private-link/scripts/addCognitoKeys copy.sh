#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

getHubStackOutputs() {
    echo "Retrieving Hub Stack outputs..."
    
    CLIENT_ID=$(aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --profile "${HUB_PROFILE}" \
        --query "Stacks[0].Outputs[?OutputKey=='UserPoolClientId'].OutputValue" \
        --output text)
    
    if [ -z "$CLIENT_ID" ]; then
        echo "Failed to get Cognito Client ID from hub stack"
        return 1
    fi

    echo "Cognito Client ID: $CLIENT_ID"
    return 0
}

getUserCredentials() {
    echo "Please enter your credentials:"
    read -p "Enter Username: " USERNAME
    read -sp "Enter Password: " PASSWORD
    echo ""  # Add a newline after password input

    if [ -z "$USERNAME" ] || [ -z "$PASSWORD" ]; then
        echo "Username or password cannot be empty"
        return 1
    fi

    return 0
}

getIdToken() {
    echo "Retrieving ID token..."
    AWS_REGION=$(aws configure get region --profile ${HUB_PROFILE})
    ID_TOKEN=$(curl --location "https://cognito-idp.${AWS_REGION}.amazonaws.com/" \
        --silent \
        --header 'X-Amz-Target: AWSCognitoIdentityProviderService.InitiateAuth' \
        --header 'Content-Type: application/x-amz-json-1.1' \
        --data-raw "{
            \"AuthFlow\": \"USER_PASSWORD_AUTH\",
            \"ClientId\": \"$CLIENT_ID\",
            \"AuthParameters\": {
                \"USERNAME\": \"$USERNAME\",
                \"PASSWORD\": \"$PASSWORD\"
            }
        }" | jq -r '.AuthenticationResult.IdToken')

    if [ -z "$ID_TOKEN" ] || [ "$ID_TOKEN" == "null" ]; then
        echo "Failed to get ID token. Please check your credentials."
        return 1
    fi

    return 0
}

exportIdToken() {
    echo "Exporting ID token...${ID_TOKEN}"
    export ID_TOKEN
    
    if [ -z "$ID_TOKEN" ]; then
        echo "Failed to export ID token"
        return 1
    fi

    echo "ID Token successfully exported"
    return 0
}

# Main execution
echo "Getting Cognito authentication token..."

# Get Hub Stack outputs
if ! getHubStackOutputs; then
    echo "Failed to get hub stack outputs."
    exit 1
fi

# Get user credentials
if ! getUserCredentials; then
    echo "Failed to get user credentials."
    exit 1
fi

# Get ID token
if ! getIdToken; then
    echo "Failed to get ID token."
    exit 1
fi

# Export ID token
if ! exportIdToken; then
    echo "Failed to export ID token."
    exit 1
fi

echo "Successfully retrieved and exported ID token."
exit 0
