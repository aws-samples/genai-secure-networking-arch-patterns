#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the account ID using STS
HUB_ACCOUNT_ID=$(aws sts get-caller-identity --profile ${HUB_PROFILE} --query 'Account' --output text)
#echo "Hub Account ID: $HUB_ACCOUNT_ID"

# Get the current region using STS
AWS_REGION=$(aws configure get region --profile ${HUB_PROFILE})
#echo "AWS Region: $AWS_REGION"

# Get outputs from Hub Stack
MappingDynamoDBTable=$(aws cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query "Stacks[0].Outputs[?OutputKey=='MappingDynamoDBTable'].OutputValue" --output text --profile ${HUB_PROFILE} )
TEMP_FILE="formatted_items.json"

# Read the contents of items.json
json_content=$(cat ./items.json)

# Start the output JSON
output="{\"$MappingDynamoDBTable\": ["

# Loop through each item in the JSON
for row in $(echo "${json_content}" | jq -c '.[]'); do
    tenant_id=$(echo $row | jq -r '.tenant_id.S')
    account_id=$(echo $row | jq -r '.account_id.S')
    
    # Create the PutRequest item
    item=$(jq -n --arg tenant_id "$tenant_id" --arg account_id "$account_id" \
        '{"PutRequest": {"Item": {"tenant_id": {"S": $tenant_id}, "account_id": {"S": $account_id}}}}')
    
    # Append the item to the output
    output+="$item,"
done

# Remove the trailing comma
output=${output%,}

# Close the JSON
output+=']}'

# Save the output to the temp file
echo $output | jq . > $TEMP_FILE

# Execute the batch-write-item command
aws dynamodb batch-write-item --request-items file://$TEMP_FILE --profile ${HUB_PROFILE}

# Clean up temporary file
rm $TEMP_FILE
