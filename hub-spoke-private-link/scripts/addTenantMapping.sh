#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the DynamoDB table name
DYNAMODB_MAPPING_TABLE=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`MappingDynamoDBTable`].OutputValue' --output text)
echo "Inserting mapping record into DynamoDB table : $DYNAMODB_MAPPING_TABLE"

# Get assume role from spoke stack
TENANT1_ASSUME_ROLE=$(aws --profile $SPOKE_PROFILE cloudformation describe-stacks --stack-name $SPOKE_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`CrossAccountRoleArn`].OutputValue' --output text)

#Update the mapping table for tenant1.
db_insert_response=$(aws --profile $HUB_PROFILE dynamodb put-item --table-name "$DYNAMODB_MAPPING_TABLE" --item '{"tenant_id": {"S": "tenant1"}, "cross_account_role_arn": {"S": "'"$TENANT1_ASSUME_ROLE"'"}, "model_id": {"S": "'"$TENANT1_MODEL"'"}}' --return-consumed-capacity TOTAL)
# Retrieve the mapping record
db_get_response=$(aws --profile $HUB_PROFILE dynamodb get-item --table-name "$DYNAMODB_MAPPING_TABLE" --key '{"tenant_id": {"S": "tenant1"}}' --return-consumed-capacity TOTAL)


# #Update the mapping table for tenant2.
# # Get assume role from spoke stack
# TENANT2_ASSUME_ROLE=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`CrossAccountRoleArn`].OutputValue' --output text)

# db_insert_response=$(aws --profile $HUB_PROFILE dynamodb put-item --table-name "$DYNAMODB_MAPPING_TABLE" --item '{"tenant_id": {"S": "tenant2"}, "cross_account_role_arn": {"S": "'"$TENANT2_ASSUME_ROLE"'"}, "model_id": {"S": "'"$TENANT2_SM_INFERENCE_ENDPOINT"'"}}' --return-consumed-capacity TOTAL)
# # Retrieve the mapping record
# db_get_response=$(aws --profile $HUB_PROFILE dynamodb get-item --table-name "$DYNAMODB_MAPPING_TABLE" --key '{"tenant_id": {"S": "tenant2"}}' --return-consumed-capacity TOTAL)

# echo "Inserted mapping: $db_get_response"