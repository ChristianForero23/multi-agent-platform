"""
Chainlit data layer on PostgreSQL Flexible Server (asyncpg).

Implements BaseDataLayer to persist threads (conversations),
steps (messages) and users in the PostgreSQL server tables.
Tables are created automatically if they do not exist.
"""
import json
import logging
from datetime import datetime, timezone
from typing import TYPE_CHECKING, Dict, List, Optional

import asyncpg
import chainlit as cl
from chainlit.data import BaseDataLayer
from chainlit.types import (
    Feedback,
    PageInfo,
    PaginatedResponse,
    Pagination,
    ThreadDict,
    ThreadFilter,
)
from chainlit.user import PersistedUser, User
from chainlit.step import StepDict

if TYPE_CHECKING:
    from chainlit.element import Element, ElementDict

logger = logging.getLogger(__name__)

_DDL = """
CREATE TABLE IF NOT EXISTS conversation_users (
    id          TEXT PRIMARY KEY,
    identifier  TEXT UNIQUE NOT NULL,
    metadata    JSONB        DEFAULT '{}',
    created_at  TIMESTAMPTZ  DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS conversations (
    id              TEXT PRIMARY KEY,
    name            TEXT,
    user_id         TEXT,
    user_identifier TEXT,
    created_at      TIMESTAMPTZ DEFAULT NOW(),
    updated_at      TIMESTAMPTZ DEFAULT NOW(),
    metadata        JSONB       DEFAULT '{}',
    tags            TEXT[]      DEFAULT '{}'
);

CREATE TABLE IF NOT EXISTS conversation_steps (
    id          TEXT PRIMARY KEY,
    thread_id   TEXT REFERENCES conversations(id) ON DELETE CASCADE,
    step_data   JSONB        NOT NULL,
    created_at  TIMESTAMPTZ  DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS conversation_elements (
    id           TEXT PRIMARY KEY,
    thread_id    TEXT REFERENCES conversations(id) ON DELETE CASCADE,
    element_data JSONB       NOT NULL,
    created_at   TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS audit_log (
    id               BIGSERIAL    PRIMARY KEY,
    thread_id        TEXT,
    user_identifier  TEXT,
    query            TEXT,
    response         TEXT,
    agent            TEXT,
    created_at       TIMESTAMPTZ  DEFAULT NOW()
);
"""


class PostgresDataLayer(BaseDataLayer):
    """Chainlit data layer backed by PostgreSQL Flexible Server."""

    def __init__(self, connection_string: str):
        self._conn_str = connection_string
        self._pool: asyncpg.Pool | None = None

    async def _get_pool(self) -> asyncpg.Pool:
        if self._pool is None:
            self._pool = await asyncpg.create_pool(
                dsn=self._conn_str,
                min_size=1,
                max_size=5,
                ssl="require",
            )
            async with self._pool.acquire() as conn:
                await conn.execute(_DDL)
            logger.info("PostgresDataLayer: pool creado y tablas verificadas.")
        return self._pool

    # ── Users ─────────────────────────────────────────────────────────────────

    async def create_user(self, user: User) -> Optional[PersistedUser]:
        try:
            pool = await self._get_pool()
            user_id = f"user_{user.identifier}"
            created_at = datetime.now(timezone.utc).isoformat()
            async with pool.acquire() as conn:
                await conn.execute(
                    """
                    INSERT INTO conversation_users (id, identifier, metadata, created_at)
                    VALUES ($1, $2, $3, $4)
                    ON CONFLICT (id) DO UPDATE
                        SET metadata = EXCLUDED.metadata
                    """,
                    user_id,
                    user.identifier,
                    json.dumps(user.metadata or {}),
                    datetime.now(timezone.utc),
                )
            return PersistedUser(
                id=user_id,
                identifier=user.identifier,
                metadata=user.metadata,
                createdAt=created_at,
            )
        except Exception:
            logger.exception("Error creating user in PostgreSQL.")
            return None

    async def get_user(self, identifier: str) -> Optional[PersistedUser]:
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                row = await conn.fetchrow(
                    "SELECT * FROM conversation_users WHERE identifier = $1",
                    identifier,
                )
            if row:
                return PersistedUser(
                    id=row["id"],
                    identifier=row["identifier"],
                    metadata=json.loads(row["metadata"] or "{}"),
                    createdAt=row["created_at"].isoformat(),
                )
        except Exception:
            logger.exception("Error getting user from PostgreSQL.")
        return None

    # ── Threads ───────────────────────────────────────────────────────────────

    async def get_thread_author(self, thread_id: str) -> str:
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                row = await conn.fetchrow(
                    "SELECT user_identifier FROM conversations WHERE id = $1",
                    thread_id,
                )
            return row["user_identifier"] if row and row["user_identifier"] else ""
        except Exception:
            logger.exception("Error getting thread author from PostgreSQL.")
            return ""

    async def update_thread(
        self,
        thread_id: str,
        name: Optional[str] = None,
        user_id: Optional[str] = None,
        metadata: Optional[Dict] = None,
        tags: Optional[List[str]] = None,
    ):
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                existing = await conn.fetchrow(
                    "SELECT id FROM conversations WHERE id = $1", thread_id
                )
                if not existing:
                    await conn.execute(
                        """
                        INSERT INTO conversations (id, name, user_id, user_identifier, metadata, tags)
                        VALUES ($1, $2, $3, $4, $5, $6)
                        """,
                        thread_id,
                        name,
                        user_id,
                        user_id.removeprefix("user_") if user_id else None,
                        json.dumps(metadata or {}),
                        tags or [],
                    )
                else:
                    sets, vals, idx = [], [], 1
                    if name is not None:
                        sets.append(f"name = ${idx}"); vals.append(name); idx += 1
                    if user_id is not None:
                        sets.append(f"user_id = ${idx}"); vals.append(user_id); idx += 1
                        sets.append(f"user_identifier = ${idx}")
                        vals.append(user_id.removeprefix("user_")); idx += 1
                    if metadata is not None:
                        sets.append(f"metadata = ${idx}"); vals.append(json.dumps(metadata)); idx += 1
                    if tags is not None:
                        sets.append(f"tags = ${idx}"); vals.append(tags); idx += 1
                    if sets:
                        sets.append(f"updated_at = ${idx}"); vals.append(datetime.now(timezone.utc)); idx += 1
                        vals.append(thread_id)
                        await conn.execute(
                            f"UPDATE conversations SET {', '.join(sets)} WHERE id = ${idx}",
                            *vals,
                        )
        except Exception:
            logger.exception("Error updating thread in PostgreSQL.")

    async def delete_thread(self, thread_id: str):
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                # CASCADE deletes steps and elements automatically
                await conn.execute(
                    "DELETE FROM conversations WHERE id = $1", thread_id
                )
        except Exception:
            logger.exception("Error deleting thread from PostgreSQL.")

    async def list_threads(
        self, pagination: Pagination, filter: ThreadFilter
    ) -> PaginatedResponse:
        try:
            pool = await self._get_pool()
            conditions = ["1=1"]
            vals: list = []
            idx = 1

            if filter.userId:
                conditions.append(f"user_id = ${idx}"); vals.append(filter.userId); idx += 1
            if filter.search:
                conditions.append(f"name ILIKE ${idx}"); vals.append(f"%{filter.search}%"); idx += 1

            offset = int(pagination.cursor) if pagination.cursor else 0
            limit = pagination.first + 1
            vals += [limit, offset]

            where = " AND ".join(conditions)
            async with pool.acquire() as conn:
                rows = await conn.fetch(
                    f"""
                    SELECT * FROM conversations
                    WHERE {where}
                    ORDER BY created_at DESC
                    LIMIT ${idx} OFFSET ${idx + 1}
                    """,
                    *vals,
                )

            has_next = len(rows) > pagination.first
            rows = rows[: pagination.first]

            threads = [
                ThreadDict(
                    id=r["id"],
                    createdAt=r["created_at"].isoformat(),
                    name=r["name"],
                    userId=r["user_id"],
                    userIdentifier=r["user_identifier"],
                    tags=list(r["tags"] or []),
                    metadata=json.loads(r["metadata"] or "{}"),
                    steps=[],
                    elements=[],
                )
                for r in rows
            ]

            next_cursor = str(offset + pagination.first) if has_next else None
            return PaginatedResponse(
                data=threads,
                pageInfo=PageInfo(
                    hasNextPage=has_next,
                    startCursor=str(offset) if threads else None,
                    endCursor=next_cursor,
                ),
            )
        except Exception:
            logger.exception("Error listing threads from PostgreSQL.")
            return PaginatedResponse(
                data=[],
                pageInfo=PageInfo(hasNextPage=False, startCursor=None, endCursor=None),
            )

    async def get_thread(self, thread_id: str) -> Optional[Dict]:
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                thread_row = await conn.fetchrow(
                    "SELECT * FROM conversations WHERE id = $1", thread_id
                )
                step_rows = await conn.fetch(
                    "SELECT step_data FROM conversation_steps WHERE thread_id = $1 ORDER BY created_at",
                    thread_id,
                )
                element_rows = await conn.fetch(
                    "SELECT element_data FROM conversation_elements WHERE thread_id = $1",
                    thread_id,
                )

            if not thread_row:
                return None

            return {
                "id": thread_row["id"],
                "createdAt": thread_row["created_at"].isoformat(),
                "name": thread_row["name"],
                "userId": thread_row["user_id"],
                "userIdentifier": thread_row["user_identifier"],
                "tags": list(thread_row["tags"] or []),
                "metadata": json.loads(thread_row["metadata"] or "{}"),
                "steps": [json.loads(r["step_data"]) for r in step_rows],
                "elements": [json.loads(r["element_data"]) for r in element_rows],
            }
        except Exception:
            logger.exception("Error getting thread from PostgreSQL.")
            return None

    # ── Steps ─────────────────────────────────────────────────────────────────

    async def create_step(self, step_dict: StepDict):
        try:
            pool = await self._get_pool()
            thread_id = step_dict.get("threadId")
            async with pool.acquire() as conn:
                async with conn.transaction():
                    if thread_id:
                        # Chainlit may emit the first step before calling
                        # update_thread() for that thread. Without this, the
                        # following INSERT violates the FK conversation_steps_thread_id_fkey
                        # and the conversation never shows up in the panel.
                        await conn.execute(
                            """
                            INSERT INTO conversations (id)
                            VALUES ($1)
                            ON CONFLICT (id) DO NOTHING
                            """,
                            thread_id,
                        )
                    await conn.execute(
                        """
                        INSERT INTO conversation_steps (id, thread_id, step_data)
                        VALUES ($1, $2, $3)
                        ON CONFLICT (id) DO UPDATE SET step_data = EXCLUDED.step_data
                        """,
                        step_dict.get("id"),
                        thread_id,
                        json.dumps(step_dict),
                    )
        except Exception:
            logger.exception("Error creating step in PostgreSQL.")

    async def update_step(self, step_dict: StepDict):
        await self.create_step(step_dict)

    async def delete_step(self, step_id: str):
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                await conn.execute(
                    "DELETE FROM conversation_steps WHERE id = $1", step_id
                )
        except Exception:
            logger.exception("Error deleting step from PostgreSQL.")

    # ── Elements ──────────────────────────────────────────────────────────────

    async def create_element(self, element: "Element"):
        try:
            pool = await self._get_pool()
            element_dict = element.to_dict()
            element_id = element_dict.get("id") or element.id
            thread_id = element_dict.get("threadId") or getattr(element, "thread_id", None)
            async with pool.acquire() as conn:
                async with conn.transaction():
                    if thread_id:
                        # Same guard as create_step: avoids violating
                        # conversation_elements_thread_id_fkey if the element
                        # arrives before update_thread() for that thread.
                        await conn.execute(
                            """
                            INSERT INTO conversations (id)
                            VALUES ($1)
                            ON CONFLICT (id) DO NOTHING
                            """,
                            thread_id,
                        )
                    await conn.execute(
                        """
                        INSERT INTO conversation_elements (id, thread_id, element_data)
                        VALUES ($1, $2, $3)
                        ON CONFLICT (id) DO UPDATE SET element_data = EXCLUDED.element_data
                        """,
                        element_id,
                        thread_id,
                        json.dumps(element_dict),
                    )
        except Exception:
            logger.exception("Error creating element in PostgreSQL.")

    async def get_element(
        self, thread_id: str, element_id: str
    ) -> Optional["ElementDict"]:
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                row = await conn.fetchrow(
                    "SELECT element_data FROM conversation_elements WHERE id = $1",
                    element_id,
                )
            if row:
                return json.loads(row["element_data"])
        except Exception:
            logger.exception("Error getting element from PostgreSQL.")
        return None

    async def delete_element(
        self, element_id: str, thread_id: Optional[str] = None
    ):
        try:
            pool = await self._get_pool()
            async with pool.acquire() as conn:
                await conn.execute(
                    "DELETE FROM conversation_elements WHERE id = $1", element_id
                )
        except Exception:
            logger.exception("Error deleting element from PostgreSQL.")

    # ── Feedback (not implemented in PoC) ─────────────────────────────────────

    async def upsert_feedback(self, feedback: Feedback) -> str:
        return ""

    async def delete_feedback(self, feedback_id: str) -> bool:
        return False

    # ── Misc ──────────────────────────────────────────────────────────────────

    async def get_favorite_steps(self, user_id: str) -> List["StepDict"]:
        return []

    async def build_debug_url(self) -> str:
        return ""

    async def close(self) -> None:
        if self._pool:
            await self._pool.close()
            self._pool = None
