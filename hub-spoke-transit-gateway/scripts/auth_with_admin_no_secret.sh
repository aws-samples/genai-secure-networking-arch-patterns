#!/bin/bash

# Set variables
client_id="5q6nqv0oi9l9tt32adjqlccjlj"
username="tenant1+user@mail.com"
password="Welcome1234#"

# Try using ADMIN_USER_PASSWORD_AUTH flow which doesn't require SECRET_HASH
# Note: This requires appropriate IAM permissions
aws cognito-idp admin-initiate-auth \
  --user-pool-id "REPLACE_WITH_USER_POOL_ID" \
  --client-id "$client_id" \
  --auth-flow ADMIN_USER_PASSWORD_AUTH \
  --auth-parameters USERNAME="$username",PASSWORD="$password" \
  --profile hub-account