import os
import redis
from dotenv import load_dotenv
from pathlib import Path
from langchain_community.utilities import SQLDatabase
from langchain_openai import ChatOpenAI

env_path = Path(__file__).resolve().parents[1] / ".env"
load_dotenv(dotenv_path=env_path)

LLM_PROVIDER = os.getenv("LLM_PROVIDER", "openai")
POSTGRES_STRING = os.getenv("POSTGRES_STRING")
REDIS_HOST = os.getenv("REDIS_HOST", "localhost")
REDIS_PORT = os.getenv("REDIS_PORT", "6379")

# Database Connection
engine_args = {}
sql_db = SQLDatabase.from_uri(POSTGRES_STRING, engine_args=engine_args)
redis_client = redis.Redis(host=REDIS_HOST, port=REDIS_PORT, decode_responses=True)


# LLM Factory
def get_llm(temperature=0):
    if LLM_PROVIDER == "openai":
        return ChatOpenAI(
            model=os.getenv("OPENAI_MODEL", "gpt-4o"),
            api_key=os.getenv("OPENAI_API_KEY"),
            temperature=temperature,
            max_tokens=1000
        )
    # for future changes to a local LLM
    elif LLM_PROVIDER == "ollama":
        # return OllamaLLM(
            # model=OLLAMA_MODEL,
            # base_url=OLLAMA_BASE_URL,
            # temperature=temperature,
        # )
        raise ValueError(f"Unknown Provider: {LLM_PROVIDER}")
    else:
        raise ValueError(f"Unknown Provider: {LLM_PROVIDER}")
