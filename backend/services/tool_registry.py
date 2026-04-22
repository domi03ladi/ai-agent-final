from langchain_core.tools import tool
from backend.services.sql_data_service import SqlDataService
from backend.services.redis_service import RedisDataService

redis_service = RedisDataService()
sql_service = SqlDataService()


@tool(return_direct=True)
def get_historical_production_data(question: str):
    """
    USE THIS TOOL IF:
    - The question refers to the past (e.g. ‘yesterday’, ‘last week’, ‘an hour ago’).
    - If the user wants to know about historical production data, trends, summaries, statistics or averages.
    - The question is about completed jobs, historical alarms, or specific production orders.

    Args:
        question: The natural language question from the user.
    """
    return sql_service.process_request(question)


@tool(return_direct=True)
def get_live_shopfloor_data(question: str):
    """
    USE THIS TOOL IF:
    - The user is asking for the CURRENT status (e.g., 'now', 'at the moment', 'currently', 'present').
    - The question concerns the real-time status of machines / workcells, tools, operations or orders.
    - The user asks what is currently running or active.
    - The user is asking for a specific machine status like 'How is DEMA1023 running?'.

    Args:
        question: The natural language question from the user.
    """
    return redis_service.process_request(question)
