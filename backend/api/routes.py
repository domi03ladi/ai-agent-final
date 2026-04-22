from fastapi import APIRouter, Depends
from backend.api.schemas import PromptRequest, AgentResponse
from backend.agents.shopfloor_router import ShopfloorRouter

router = APIRouter()
agent = ShopfloorRouter()


@router.post("/generate", response_model=AgentResponse)
def generate_answer(req: PromptRequest):
    result = agent.process_message(req.prompt)
    return result


@router.get("/health")
def health():
    return {"status": "ok"}
