#!/bin/bash

# Set variables
client_id="5q6nqv0oi9l9tt32adjqlccjlj"
username="tenant1+user@mail.com"
password="Welcome1234#"

# Use USER_PASSWORD_AUTH without SECRET_HASH
curl --location 'https://cognito-idp.us-east-1.amazonaws.com/' \
  --header 'X-Amz-Target: AWSCognitoIdentityProviderService.InitiateAuth' \
  --header 'Content-Type: application/x-amz-json-1.1' \
  --data-raw '{
    "AuthFlow": "USER_PASSWORD_AUTH",
    "ClientId": "'"$client_id"'",
    "AuthParameters": {
        "USERNAME": "'"$username"'",
        "PASSWORD": "'"$password"'"
    }
}'