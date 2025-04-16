from flask import Flask, request
import boto3
from botocore.exceptions import ClientError
import os
from litellm import completion
from litellm.exceptions import AuthenticationError, BadRequestError, RateLimitError
import litellm
import logging
import json
import time
import urllib.request
from jose import jwk, jwt
from jose.utils import base64url_decode
from datetime import datetime
from flask import jsonify

litellm._turn_on_debug()

aws_region = os.environ.get('AWS_REGION_NAME')

# Create a Flask app
app = Flask(__name__)

# Configure logging
logging.basicConfig(level=logging.DEBUG, format='%(asctime)s - %(levelname)s - %(message)s')

def get_jwks_keys():
    try:
        jwks_ssm_parameter = os.environ.get('JWKS_SSM_PARAMETER')
        if not jwks_ssm_parameter:
            logging.error("JWKS_SSM_PARAMETER environment variable not set")
            raise ValueError("JWKS_SSM_PARAMETER environment variable not set")

        ssm_client = boto3.client('ssm', region_name=aws_region)
        
        logging.info(f"Retrieving JWKS from SSM parameter: {jwks_ssm_parameter}")
        response = ssm_client.get_parameter(Name=jwks_ssm_parameter)
        
        if 'Parameter' not in response or 'Value' not in response['Parameter']:
            logging.error(f"Invalid SSM parameter response: {response}")
            raise ValueError("Invalid SSM parameter response")

        parameter_value_str = response['Parameter']['Value']
        
        logging.debug(f"Retrieved JWKS value: {parameter_value_str}")
        jwks = json.loads(parameter_value_str)
        
        if 'keys' not in jwks:
            logging.error(f"No 'keys' found in JWKS: {jwks}")
            raise ValueError("Invalid JWKS format - no 'keys' found")
            
        keys = jwks['keys']
        if not keys:
            logging.error("JWKS 'keys' array is empty")
            raise ValueError("JWKS 'keys' array is empty")
            
        logging.info(f"Successfully retrieved {len(keys)} JWKS keys")
        return keys

    except ClientError as e:
        logging.error(f"AWS SSM error: {str(e)}")
        raise
    except json.JSONDecodeError as e:
        logging.error(f"Invalid JSON in SSM parameter: {str(e)}")
        raise ValueError(f"Invalid JSON in SSM parameter: {str(e)}")
    except Exception as e:
        logging.error(f"Error retrieving JWKS keys: {str(e)}")
        raise

def validate_token(token):

    # # Use if application has internet access to retrieve JWKS
    # cognito_user_pool = os.environ['COGNITO_USER_POOL_ID']
    # keys_url = 'https://cognito-idp.{}.amazonaws.com/{}/.well-known/jwks.json'.format(aws_region, cognito_user_pool)
    # with urllib.request.urlopen(keys_url) as f:
    #     response = f.read()
    # keys = json.loads(response.decode('utf-8'))['keys']

    # Get JWKS from SSM Parameter
    keys = get_jwks_keys()
    
    if not keys:
        logging.error("No JWKS keys available")
        return False

    # get the kid from the headers prior to verification
    headers = jwt.get_unverified_headers(token)
    if 'kid' not in headers:
        logging.error("No 'kid' found in token headers")
        return False
        
    kid = headers['kid']
    logging.debug(f"Token kid: {kid}")

    # search for the kid in the downloaded public keys
    key_index = -1
    for i in range(len(keys)):
        if kid == keys[i]['kid']:
            key_index = i
            break

    if key_index == -1:
        print('Public key not found in jwks.json')
        return False

    # construct the public key
    public_key = jwk.construct(keys[key_index])

    # get the last two sections of the token,
    # message and signature (encoded in base64)
    message, encoded_signature = str(token).rsplit('.', 1)

    # decode the signature
    decoded_signature = base64url_decode(encoded_signature.encode('utf-8'))

    # verify the signature
    if not public_key.verify(message.encode("utf8"), decoded_signature):
        print('Signature verification failed')
        return False

    print('Signature successfully verified')

    # since we passed the verification, we can now safely
    # use the unverified claims
    claims = jwt.get_unverified_claims(token)

    # additionally we can verify the token expiration
    if time.time() > claims['exp']:
        print('Token is expired')
        return False

    # and the Audience  (use claims['client_id'] if verifying an access token)
    if claims['token_use'] != "id":
        print('Only ID Token is accepted')
        return False

    # now we can use the claims
    print(claims)
    return claims

def get_tenant_account_mapping(tenant_id):

    ddb_table_name = os.environ.get('DDB_TABLE_NAME')
    dynamodb = boto3.resource('dynamodb')
    table = dynamodb.Table(ddb_table_name)
    response = table.get_item(
        Key={
            "tenant_id": tenant_id
        },
        ProjectionExpression='account_id'
    )
    return response['Item']['account_id']


def assume_cross_account_role(account_id, role_name):
    logging.info(f"Assuming role: {role_name} in account: {account_id}")
    # Create an STS client
    sts_client = boto3.client('sts', region_name=aws_region, endpoint_url=f'https://sts.{aws_region}.amazonaws.com')
    try:
        # Assume the cross-account role
        assumed_role_object = sts_client.assume_role(
            RoleArn=f"arn:aws:iam::{account_id}:role/{role_name}",
            RoleSessionName="BedrockAssumeRoleSession"
        )

        # Retrieve the temporary credentials
        credentials = assumed_role_object['Credentials']
        bedrock = boto3.client(
            service_name="bedrock-runtime",
            region_name=aws_region,
            aws_access_key_id=credentials['AccessKeyId'],
            aws_secret_access_key=credentials['SecretAccessKey'],
            aws_session_token=credentials['SessionToken'],
        )

        print(f"Successfully assumed role: {role_name} in account: {account_id}")

        return bedrock

    except ClientError as e:
        logging.error(f"Error assuming role: {e}")
        print(f"Error assuming role: {e}")
        raise(f"Error assuming role: {e}")


@app.route('/sagemaker-test', methods=['POST'])
def test_sagemaker_endpoint():
    logging.info(f"SM endpoint call")
    current_time = datetime.now().isoformat()
    response1 = jsonify({
        "message": "Hello World from SageMaker test endpoint!",
        "timestamp": current_time
    })

    try:
        logging.info(f"before SM call2")
        response = completion(
            model="sagemaker/jumpstart-dft-meta-textgeneration-l-20250320-191832", 
            messages=[{ "content": "what is the recipe of mayonnaise?","role": "user"}],
            temperature=0.2,
            max_tokens=500
        )
        logging.info(f"after SM call2")
        logging.info(f"after SM call response2 {response}")

        #response1 = response['choices'][0]['message']['content']
        response1 = jsonify({
            "message": response['choices'][0]['message']['content'],
            "timestamp": current_time
        })


    except Exception as e:
        logging.error(f"Error calling SageMaker2: {str(e)}")
        return {"error": str(e)}, 500

    return response1


@app.route('/', methods=['POST'])
def make_aws_api_call():
    tenant_id = None  # Initialize tenant_id

    # Extract the JWT token from the request
    try:
        token = request.headers.get('Authorization')
        if not token:
            return {"error": "No Authorization header present"}, 401
        
        token = token.replace("Bearer ", "")
        logging.info(f"before validation")
        claims = validate_token(token)
        logging.info(f"after validation")
        
        if not claims:
            return {"error": "Invalid token"}, 401
            
        tenant_id = claims.get('custom:tenant_id')
        logging.info(f"tenant_id: {tenant_id}")

        if not tenant_id:
            logging.error("No tenant ID found in token")
            return {"error": "No tenant ID found in token"}, 400
            
    except Exception as e:
        logging.error(f"Token validation error: {str(e)}")
        return {"error": "Authentication failed"}, 401

    # Extract the LLM prompt from the request body
    try:
        prompt = request.json.get('prompt')
        model = request.json.get('model')
        logging.info(f"prompt: {prompt}")
        logging.info(f"model: {model}")

        if not prompt or not model:
            return {"error": "Missing prompt or model in request body"}, 400

    except Exception as e:
        logging.error(f"Request body parsing error: {str(e)}")
        return {"error": "Invalid request body"}, 400

    # Look up the AWS account ID from the tenant mapping Dynamodb table
    try:
        aws_account_id = get_tenant_account_mapping(tenant_id)
        logging.info(f"aws_account_id: {aws_account_id}")
    except ClientError as e:
        message = e.response['Error']['Message']
        logging.error(f"Error retrieving account_id: {message}")
        return {"error": "No AWS Account Mapping for provided tenant ID"}, 400
    except Exception as e:
        logging.error(f"Error processing request: {str(e)}")
        return {"error": str(e)}, 500

    if not aws_account_id:
        logging.error("No AWS Account Mapping for provided tenant ID")
        return {"error": "No AWS Account Mapping for this tenant ID"}, 400

    # Assume the role in the AWS account
    try:
        bedrock_role = os.environ.get('BEDROCK_ROLE')
        logging.info(f"bedrock_role: {bedrock_role}")
        if not bedrock_role:
            logging.error("BEDROCK_ROLE environment variable not set")
            return {"error": "BEDROCK_ROLE environment variable not set"}, 500
            
        bedrock = assume_cross_account_role(aws_account_id, bedrock_role)
        logging.info(f"bedrock cross account role: {bedrock}")
        # Call litellm
        response = completion(
            model=model,
            messages=[{"content": prompt, "role": "user"}],
            aws_bedrock_client=bedrock,
        )
        return response['choices'][0]['message']['content']
        
    except exceptions.PermissionDeniedError:
        return {"error": f"Access denied to model {model} in account {aws_account_id}"}, 403
    except Exception as e:
        logging.error(f"Error calling Bedrock: {str(e)}")
        return {"error": str(e)}, 500

@app.route('/', methods=['GET'])
def health_check():
    return {"status": "healthy123"}, 200

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=False)