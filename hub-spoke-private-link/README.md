# LLM Proxy VPC Endpoint Implementation
This solution demonstrates how to implement a private centralized proxy for LLM invocations in a multi-account AWS environment to achieve increased security and scalability 

## Deployment Steps
To deploy the solution, follow the steps below

### Build Docker image and store in image repository
1. Build the application docker image

    `VERSION=<Set Version ID/name>`

    `docker build --no-cache -t llm-proxy-app-ecr:$VERSION ./app/`

2. Create ECR Repository and push image to ECR

    `AWS_ACCOUNT_ID=<Set Account ID>`

    `aws ecr create-repository --repository-name llm-proxy`

    `aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com`

    `IMAGE_REPO=$(aws ecr describe-repositories --repository-names llm-proxy --query 'repositories[0].repositoryUri' --output text)`

    `docker tag llm-proxy-app-ecr:$VERSION $IMAGE_REPO:$VERSION`

    `docker push $IMAGE_REPO:$VERSION`

    **Note**: Take note of the Image URL (E.g. <ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/llm-proxy:v1)

### Deploy CloudFormation Templates 

1. Launch Tenant resources template

    ```
    aws cloudformation create-stack --stack-name TenantResourcesStack --template-body file://cloudformation/tenantResources.yaml --parameters \
    ParameterKey=SourceAccountId,ParameterValue=<Enter the Hub Account ID> \
    --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM
    ```

2. Launch provider resources template

    ```
    aws cloudformation create-stack --stack-name ProviderResourcesStack --template-body file://cloudformation/providerResources.yaml --parameters \
    ParameterKey=ECRImage,ParameterValue=<Enter the ECR Image URL> \
    --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM
    ```
    **Note**: Take note of the VPC Endpoint Service Name from the stack output `VPCEndpointServiceName`

3. Launch consumer resources template

    ```
    aws cloudformation create-stack --stack-name ConsumerResourcesStack --template-body file://cloudformation/consumerResources.yaml --parameters \
    ParameterKey=VPCEndpointServiceId,ParameterValue=<Enter the VPC Endpoint Service from the Provider Stack> \
    --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM
    ```

## Testing Solution 
To test the solution, follow the below steps

1) Retrieve DynamoDB table name, Cognito userpool name and userpool client ID, JWKS SSM parameter from the provider resources cloudformation stack
2) Provision user in Cognito, add tenant ID attribute to the user with name "tenant_id"
3) Downlaod userpool JWKS and store in JWKS SSM parameter 
4) Add tenant to AWS account mapping to DynamoDB table
5) Retrieve Proxy endpoint URL from consumer resources cloudformation stack output "AppEndpoint"
6) Authenticate with cognito to get jwt token
7) send request to app endpoint url, add ID token from jwt token retriebed from cognito to authorization header

