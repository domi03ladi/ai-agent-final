from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from backend.api import routes
import sys
import os

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

env_origins = os.getenv("ALLOWED_ORIGINS", "http://localhost:4200")


origins = [origin.strip() for origin in env_origins.split(",")]

app = FastAPI()


app.add_middleware(
    CORSMiddleware,
    allow_origins=origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(routes.router)
