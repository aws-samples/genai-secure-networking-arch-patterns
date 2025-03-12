# LLM Proxy VPC Endpoint Implementation
This solution demonstrates how to implement a private centralized proxy for LLM invocations in a multi-account AWS environment to achieve increased security and scalability. These are just high level steps. See accompanying blog [here](aws.link.com)[TODO Update link] for detailed instructions on deployment. 

![image](images/architecture.png)

## Deployment Steps
To deploy the solution, follow the steps below

### Initial Setup/Prerequisites
To deploy the solution, these are the prerequisites that should be installed on your workstation

* AWS CLI - See here for installation instructions
* Docker - Refer to Get Docker for additional guidance
* Types of AWS Accounts:
    * Hub Account - The Centralized account that will host the LLM Proxy and all its related core resources 
    * Tenant Account - The account that hosts the GenAI Application that wants to connect to an FM on Bedrock through the LLM Proxy, the Bedrock quotas of this account will be used for the model invocation 

### Build Docker image and store in image repository
1. Create ECR Repository

    `HUB_ECR_URI=$(aws ecr create-repository --repository-name llm-proxy --query 'repository.repositoryUri' --output text)`

2. Build Docker image and push image to ECR

    `bash scripts/build_container.sh $HUB_ECR_URI`

### Deploy CloudFormation Templates 

1. Launch Hub resources template

    `bash scripts/create_hub_resources.sh $HUB_ECR_URI`


2. Launch tenant resources template

    `bash scripts/create_tenant_resources.sh`