from pydantic import BaseModel
from typing import List, Dict, Any

class PromptRequest(BaseModel):
    prompt: str

class AgentResponse(BaseModel):
    answer: str
    query: str
    data_preview: List[Dict[str, Any]]