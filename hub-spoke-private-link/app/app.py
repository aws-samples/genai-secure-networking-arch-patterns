from flask import Flask, request, jsonify
import boto3
from botocore.exceptions import ClientError
import os
from litellm import completion, completion_cost
from litellm.exceptions import PermissionDeniedError
import litellm
import logging
import json
import time
from jose import jwk, jwt
from jose.utils import base64url_decode
from datetime import datetime
from importlib.metadata import version

# Configure logging once at the application start
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

# Initialize Flask and basic configuration
app = Flask(__name__)
aws_region = os.environ.get('AWS_REGION_NAME')
litellm._turn_on_debug()

# Log LiteLLM version at startup
try:
    logger.info(f"LiteLLM Version: {version('litellm')}")
except Exception as e:
    logger.error(f"Error getting LiteLLM version: {e}")

def set_aws_env_vars(credentials):
    """Set AWS environment variables from a credentials dictionary"""
    logger.debug("Setting AWS environment variables")
    try:
        os.environ["AWS_ACCESS_KEY_ID"] = credentials["AccessKeyId"]
        os.environ["AWS_SECRET_ACCESS_KEY"] = credentials["SecretAccessKey"]
        os.environ["AWS_SESSION_TOKEN"] = credentials["SessionToken"]
        logger.debug("AWS environment variables set successfully")
    except Exception as e:
        logger.error(f"Error setting AWS environment variables: {e}")
        raise

def get_jwks_keys():
    """Retrieve JWKS keys from SSM Parameter Store"""
    jwks_ssm_parameter = os.environ.get('JWKS_SSM_PARAMETER')
    if not jwks_ssm_parameter:
        logger.error("JWKS_SSM_PARAMETER environment variable not set")
        raise ValueError("JWKS_SSM_PARAMETER environment variable not set")

    try:
        ssm_client = boto3.client('ssm', region_name=aws_region)
        response = ssm_client.get_parameter(Name=jwks_ssm_parameter)
        
        if 'Parameter' not in response or 'Value' not in response['Parameter']:
            logger.error("Invalid SSM parameter response")
            raise ValueError("Invalid SSM parameter response")

        jwks = json.loads(response['Parameter']['Value'])
        
        if 'keys' not in jwks or not jwks['keys']:
            logger.error("Invalid or empty JWKS keys")
            raise ValueError("Invalid or empty JWKS keys")
            
        logger.debug(f"Successfully retrieved {len(jwks['keys'])} JWKS keys")
        return jwks['keys']

    except Exception as e:
        logger.error(f"Error retrieving JWKS keys: {str(e)}")
        raise

def validate_token(token):
    """Validate JWT token using JWKS keys"""
    keys = get_jwks_keys()
    headers = jwt.get_unverified_headers(token)
    
    if 'kid' not in headers:
        logger.error("No 'kid' found in token headers")
        return False
        
    kid = headers['kid']
    key_index = next((i for i, key in enumerate(keys) if key['kid'] == kid), -1)

    if key_index == -1:
        logger.error('Public key not found in JWKS')
        return False

    public_key = jwk.construct(keys[key_index])
    message, encoded_signature = str(token).rsplit('.', 1)
    decoded_signature = base64url_decode(encoded_signature.encode('utf-8'))

    if not public_key.verify(message.encode("utf8"), decoded_signature):
        logger.error('Signature verification failed')
        return False

    claims = jwt.get_unverified_claims(token)

    if time.time() > claims['exp']:
        logger.error('Token is expired')
        return False

    if claims['token_use'] != "id":
        logger.error('Only ID Token is accepted')
        return False

    logger.debug('Token validation successful')
    return claims

def get_tenant_details(tenant_id):
    """Retrieve tenant details from DynamoDB"""
    ddb_table_name = os.environ.get('DDB_TABLE_NAME')
    if not ddb_table_name:
        raise ValueError("DDB_TABLE_NAME environment variable is not set")

    try:
        dynamodb = boto3.resource('dynamodb')
        table = dynamodb.Table(ddb_table_name)
        response = table.get_item(
            Key={"tenant_id": tenant_id},
            ProjectionExpression='cross_account_role_arn, model_id'
        )
        
        if 'Item' not in response:
            raise KeyError(f"Tenant ID '{tenant_id}' not found")
            
        item = response['Item']
        if not all(k in item for k in ['cross_account_role_arn', 'model_id']):
            raise KeyError(f"Missing required attributes for tenant ID '{tenant_id}'")
            
        return {
            'cross_account_role_arn': item['cross_account_role_arn'],
            'model_id': item['model_id']
        }
        
    except ClientError as e:
        logger.error(f"DynamoDB error: {e.response['Error']['Code']} - {e.response['Error']['Message']}")
        raise
    except Exception as e:
        logger.error(f"Error retrieving tenant details: {str(e)}")
        raise

def get_assumed_role_credentials(cross_account_role_arn):
    """Get AWS credentials by assuming the specified role"""
    logger.debug(f"Getting credentials for role: {cross_account_role_arn}")
    
    try:
        sts_client = boto3.client('sts', 
                                region_name=aws_region, 
                                endpoint_url=f'https://sts.{aws_region}.amazonaws.com')
        
        assumed_role = sts_client.assume_role(
            RoleArn=cross_account_role_arn,
            RoleSessionName="CrossAccountAssumeRoleSession"
        )
        return assumed_role['Credentials']

    except ClientError as e:
        logger.error(f"Error assuming role: {e}")
        raise
    except Exception as e:
        logger.error(f"Unexpected error while assuming role: {str(e)}")
        raise


@app.route('/', methods=['POST'])
def make_aws_api_call():
    """Main endpoint for processing LLM requests"""
    # Validate token and extract tenant_id
    try:
        token = request.headers.get('Authorization')
        if not token:
            return {"error": "No Authorization header present"}, 401
        
        token = token.replace("Bearer ", "")
        claims = validate_token(token)
        
        if not claims:
            return {"error": "Invalid token"}, 401
            
        tenant_id = claims.get('custom:tenant_id')
        if not tenant_id:
            logger.error("No tenant ID found in token")
            return {"error": "No tenant ID found in token"}, 400
            
    except Exception as e:
        logger.error(f"Authentication error: {str(e)}")
        return {"error": "Authentication failed"}, 401

    # Process the request
    try:
        prompt = request.json.get('prompt')
        if not prompt:
            return {"error": "Missing prompt in request body"}, 400

        tenant_details = get_tenant_details(tenant_id)
        cross_account_role_arn = tenant_details['cross_account_role_arn']
        model = tenant_details['model_id']

        credentials = get_assumed_role_credentials(cross_account_role_arn)
        set_aws_env_vars(credentials)

        response = completion(
            model=model,
            messages=[{"content": prompt, "role": "user"}]
            #Sample costs for SageMaker model - Required for optional steps.
            #input_cost_per_second=0.0391,
        )
        llm_response = response['choices'][0]['message']['content']
        token_metrics = {
            "completion_tokens": response.usage.completion_tokens,
            "prompt_tokens": response.usage.prompt_tokens,
            "total_tokens": response.usage.total_tokens
        }

        try:
            cost = completion_cost(completion_response=response)
            request_cost = f"${float(cost):.10f}"
        except Exception as cost_error:
            print(f"Cost calculation error: {str(cost_error)}")
            request_cost = "Model cost not available"
        
        return {
            "llm_response": llm_response,
            "tenant_id": tenant_id,
            "cross_account_role_arn": cross_account_role_arn,
            "model_id": model,
            "request_cost": request_cost,
            "token_metrics": token_metrics
        }
        
    except PermissionDeniedError:
        return {"error": f"Access denied to model {model}"}, 403
    except Exception as e:
        logger.error(f"Error processing request: {str(e)}")
        return {"error": str(e)}, 500

@app.route('/', methods=['GET'])
def health_check():
    """Health check endpoint"""
    return {"status": "healthy"}, 200

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=False)
