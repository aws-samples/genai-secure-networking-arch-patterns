import sagemaker
from sagemaker.jumpstart.model import JumpStartModel

class LlamaModelDeployer:
    def __init__(self, model_id="meta-textgeneration-llama-3-2-1b-instruct", accept_eula=True):
        """
        Initialize the LlamaModelDeployer
        
        Args:
            model_id (str): The model ID to deploy
            accept_eula (bool): Whether to accept the EULA
        """
        self.model_id = model_id
        self.accept_eula = accept_eula
        self.predictor = None
        self.model = None

    def deploy_model(self):
        """
        Deploy the Llama model to a SageMaker endpoint
        
        Returns:
            predictor: The endpoint predictor object
        """
        try:
            # Initialize the JumpStart model
            self.model = JumpStartModel(model_id=self.model_id)
            
            # Deploy the model to an endpoint
            print(f"Deploying model {self.model_id}...")
            self.predictor = self.model.deploy(
                accept_eula=self.accept_eula,
                initial_instance_count=1,
                instance_type="ml.g5.2xlarge"  # You can change this based on your needs
            )
            
            print(f"Model deployed successfully to endpoint: {self.predictor.endpoint_name}")
            return self.predictor
            
        except Exception as e:
            print(f"Error deploying model: {str(e)}")
            raise

    def test_model(self, input_text="What is machine learning?", max_length=100):
        """
        Test the deployed model with sample input
        
        Args:
            input_text (str): The input text to test
            max_length (int): Maximum length of generated text
            
        Returns:
            str: The model's response
        """
        if not self.predictor:
            raise ValueError("Model not deployed. Please deploy the model first.")
            
        try:
            # Prepare the input payload
            payload = {
                "inputs": input_text,
                "parameters": {
                    "max_new_tokens": max_length,
                    "temperature": 0.7,
                    "return_full_text": False
                }
            }
            
            # Get prediction from the endpoint
            print("Sending request to model...")
            response = self.predictor.predict(payload)
            
            # Extract and return the generated text
            generated_text = response[0].get("generated_text", "No text generated")
            return generated_text
            
        except Exception as e:
            print(f"Error testing model: {str(e)}")
            raise

    def cleanup(self):
        """
        Clean up the deployed endpoint and model
        """
        if self.predictor:
            try:
                print("Cleaning up resources...")
                self.predictor.delete_model()
                self.predictor.delete_endpoint()
                print("Cleanup completed successfully")
            except Exception as e:
                print(f"Error during cleanup: {str(e)}")


def main():
    # Create deployer instance
    deployer = LlamaModelDeployer()
    
    try:
        # Deploy the model
        deployer.deploy_model()
        
        # Test the model with a sample input
        sample_text = "Explain the concept of machine learning in simple terms."
        response = deployer.test_model(sample_text)
        print("\nTest Results:")
        print(f"Input: {sample_text}")
        print(f"Response: {response}")
        
    except Exception as e:
        print(f"An error occurred: {str(e)}")
    
    finally:
        # Clean up resources
        deployer.cleanup()


if __name__ == "__main__":
    main()
