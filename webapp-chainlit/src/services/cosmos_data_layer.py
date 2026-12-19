import logging
from datetime import datetime, timezone
from typing import TYPE_CHECKING, Dict, List, Optional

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
from azure.cosmos import CosmosClient
from azure.cosmos.exceptions import CosmosHttpResponseError

if TYPE_CHECKING:
    from chainlit.element import Element, ElementDict

logger = logging.getLogger(__name__)

class CustomCosmosDataLayer(BaseDataLayer):
    def __init__(self, endpoint: str, key: str, database_name: str, container_name: str):
        self.endpoint = endpoint
        self.key = key
        self.database_name = database_name
        self.container_name = container_name
        self.client = CosmosClient(self.endpoint, credential=self.key)

        try:
            self.database = self.client.get_database_client(self.database_name)
            self.container = self.database.get_container_client(self.container_name)
            logger.info(f"Successfully connected to Cosmos DB: db={self.database_name}, container={self.container_name}")
        except Exception as e:
            logger.error(f"Error initializing CosmosDB client: {e}")
            raise

    async def create_user(self, user: User) -> Optional[PersistedUser]:
        try:
            doc_id = f"user_{user.identifier}"
            created_at = datetime.now(timezone.utc).isoformat()
            user_doc = {
                "id": doc_id,
                "type": "user",
                "identifier": user.identifier,
                "metadata": user.metadata,
                "createdAt": created_at,
            }
            self.container.upsert_item(user_doc)
            return PersistedUser(
                id=doc_id,
                identifier=user.identifier,
                metadata=user.metadata,
                createdAt=created_at,
            )
        except Exception as e:
            logger.error(f"Error creating user in Cosmos: {e}")
            return None

    async def get_user(self, identifier: str) -> Optional[PersistedUser]:
        try:
            query = "SELECT * FROM c WHERE c.type = 'user' AND c.identifier = @identifier"
            parameters = [{"name": "@identifier", "value": identifier}]
            items = list(self.container.query_items(query=query, parameters=parameters, enable_cross_partition_query=True))
            if items:
                doc = items[0]
                return PersistedUser(
                    id=doc.get("id", f"user_{identifier}"),
                    identifier=doc.get("identifier", identifier),
                    metadata=doc.get("metadata", {}),
                    createdAt=doc.get(
                        "createdAt",
                        datetime.now(timezone.utc).isoformat(),
                    ),
                )
        except Exception as e:
            logger.error(f"Error getting user from Cosmos: {e}")
        return None

    async def get_thread_author(self, thread_id: str) -> str:
        try:
            doc = self.container.read_item(
                item=f"thread_{thread_id}",
                partition_key=f"thread_{thread_id}",
            )
            user_id_raw = doc.get("user_id", doc.get("author", ""))
            return user_id_raw.removeprefix("user_") or ""
        except CosmosHttpResponseError as e:
            if e.status_code == 404:
                return ""
            logger.error(f"Error getting thread author from Cosmos: {e}")
            return ""
        except Exception as e:
            logger.error(f"Error getting thread author from Cosmos: {e}")
            return ""

    async def update_thread(self, thread_id: str, name: Optional[str] = None, user_id: Optional[str] = None, metadata: Optional[Dict] = None, tags: Optional[List[str]] = None):
        try:
            id_val = f"thread_{thread_id}"
            try:
                doc = self.container.read_item(item=id_val, partition_key=id_val)
            except CosmosHttpResponseError as e:
                if e.status_code == 404:
                    doc = {
                        "id": id_val,
                        "type": "thread",
                        "createdAt": datetime.now(timezone.utc).isoformat(),
                    }
                else:
                    raise

            if name: doc["name"] = name
            if user_id: doc["user_id"] = user_id
            if metadata: doc["metadata"] = metadata
            if tags: doc["tags"] = tags

            self.container.upsert_item(doc)
        except Exception as e:
            logger.error(f"Error updating thread in Cosmos: {e}")

    async def delete_thread(self, thread_id: str):
        """Cascade-deletes the thread and its associated steps and elements.

        Messages are not kept after deletion from the app, in order to
        align the technical behavior with the user's expectation
        ("delete" means permanently remove), reduce orphaned
        data in Cosmos DB and minimize compliance and
        privacy risks from unintended retention of conversations.
        """
        try:
            parameters = [{"name": "@thread_id", "value": thread_id}]

            step_query = (
                "SELECT c.id FROM c "
                "WHERE c.type = 'step' AND c.thread_id = @thread_id"
            )
            step_items = list(self.container.query_items(
                query=step_query,
                parameters=parameters,
                enable_cross_partition_query=True,
            ))
            for item in step_items:
                item_id = item.get("id")
                if item_id:
                    self.container.delete_item(
                        item=item_id,
                        partition_key=item_id,
                    )

            element_query = (
                "SELECT c.id FROM c "
                "WHERE c.type = 'element' AND c.thread_id = @thread_id"
            )
            element_items = list(self.container.query_items(
                query=element_query,
                parameters=parameters,
                enable_cross_partition_query=True,
            ))
            for item in element_items:
                item_id = item.get("id")
                if item_id:
                    self.container.delete_item(
                        item=item_id,
                        partition_key=item_id,
                    )

            self.container.delete_item(
                item=f"thread_{thread_id}",
                partition_key=f"thread_{thread_id}",
            )
        except Exception as e:
            logger.error(f"Error deleting thread from Cosmos: {e}")

    async def list_threads(
        self, pagination: Pagination, filter: ThreadFilter
    ) -> PaginatedResponse:
        try:
            conditions = ["c.type = 'thread'"]
            parameters = []

            if filter.userId:
                conditions.append("c.user_id = @userId")
                parameters.append({"name": "@userId", "value": filter.userId})

            if filter.search:
                conditions.append("CONTAINS(LOWER(c.name), LOWER(@search))")
                parameters.append({"name": "@search", "value": filter.search})

            offset = int(pagination.cursor) if pagination.cursor else 0
            limit = pagination.first + 1  # one extra to detect the next page
            parameters += [
                {"name": "@offset", "value": offset},
                {"name": "@limit", "value": limit},
            ]

            where = " AND ".join(conditions)
            query = (
                f"SELECT * FROM c WHERE {where} "
                f"ORDER BY c._ts DESC OFFSET @offset LIMIT @limit"
            )
            items = list(self.container.query_items(
                query=query,
                parameters=parameters,
                enable_cross_partition_query=True,
            ))

            has_next = len(items) > pagination.first
            items = items[:pagination.first]

            threads = []
            for doc in items:
                real_id = doc["id"].removeprefix("thread_")
                user_id_raw = doc.get("user_id", "")
                user_identifier = (
                    user_id_raw.removeprefix("user_") or None
                )
                threads.append(ThreadDict(
                    id=real_id,
                    createdAt=doc.get("createdAt", ""),
                    name=doc.get("name"),
                    userId=user_id_raw or None,
                    userIdentifier=user_identifier,
                    tags=doc.get("tags"),
                    metadata=doc.get("metadata"),
                    steps=[],
                    elements=[],
                ))

            next_cursor = str(offset + pagination.first) if has_next else None

            return PaginatedResponse(
                data=threads,
                pageInfo=PageInfo(
                    hasNextPage=has_next,
                    startCursor=str(offset) if threads else None,
                    endCursor=next_cursor,
                ),
            )
        except Exception as e:
            logger.error(f"Error listing threads from Cosmos: {e}")
            return PaginatedResponse(
                data=[],
                pageInfo=PageInfo(
                    hasNextPage=False, startCursor=None, endCursor=None
                ),
            )

    async def get_thread(self, thread_id: str) -> Optional[Dict]:
        try:
            # Read the thread doc to get metadata
            id_val = f"thread_{thread_id}"
            try:
                thread_doc = self.container.read_item(
                    item=id_val, partition_key=id_val
                )
            except CosmosHttpResponseError as e:
                if e.status_code == 404:
                    thread_doc = {}
                else:
                    raise

            # Read the thread steps
            query = (
                "SELECT * FROM c "
                "WHERE c.type = 'step' AND c.thread_id = @thread_id"
            )
            parameters = [{"name": "@thread_id", "value": thread_id}]
            items = list(self.container.query_items(
                query=query,
                parameters=parameters,
                enable_cross_partition_query=True,
            ))
            steps = [
                item["step_data"]
                for item in items
                if item.get("step_data")
            ]

            # Read the thread elements
            element_query = (
                "SELECT * FROM c "
                "WHERE c.type = 'element' AND c.thread_id = @thread_id"
            )
            element_items = list(self.container.query_items(
                query=element_query,
                parameters=parameters,
                enable_cross_partition_query=True,
            ))
            elements = [
                item["element_data"]
                for item in element_items
                if item.get("element_data")
            ]

            user_id_raw = thread_doc.get("user_id", "")
            user_identifier = user_id_raw.removeprefix("user_") or None

            return {
                "id": thread_id,
                "createdAt": thread_doc.get("createdAt", ""),
                "name": thread_doc.get("name"),
                "userId": user_id_raw or None,
                "userIdentifier": user_identifier,
                "tags": thread_doc.get("tags"),
                "metadata": thread_doc.get("metadata"),
                "steps": steps,
                "elements": elements,
            }
        except Exception as e:
            logger.error(f"Error getting thread from Cosmos: {e}")
            return None

    async def create_step(self, step_dict: StepDict):
        try:
            step_doc = {
                "id": f"step_{step_dict.get('id')}",
                "type": "step",
                "thread_id": step_dict.get("threadId"),
                "step_data": step_dict
            }
            self.container.upsert_item(step_doc)
        except Exception as e:
            logger.error(f"Error creating step in Cosmos: {e}")

    async def update_step(self, step_dict: StepDict):
        await self.create_step(step_dict) # UPSERT covers this

    async def delete_step(self, step_id: str):
        try:
            self.container.delete_item(item=f"step_{step_id}", partition_key=f"step_{step_id}")
        except Exception as e:
            logger.error(f"Error deleting step from Cosmos: {e}")

    async def delete_feedback(self, feedback_id: str) -> bool:
        logger.warning("delete_feedback is not implemented in this POC.")
        return False

    async def upsert_feedback(self, feedback: Feedback) -> str:
        logger.warning("upsert_feedback is not implemented in this POC.")
        return ""

    async def create_element(self, element: "Element"):
        try:
            element_dict = element.to_dict()
            element_id = element_dict.get("id") or element.id
            doc = {
                "id": f"element_{element_id}",
                "type": "element",
                "thread_id": element_dict.get("threadId") or element.thread_id,
                "element_data": {
                    "id": element_id,
                    "threadId": element_dict.get("threadId") or element.thread_id,
                    "type": element_dict.get("type"),
                    "name": element_dict.get("name", ""),
                    "display": element_dict.get("display", "inline"),
                    "mime": element_dict.get("mime"),
                    "forId": element_dict.get("forId"),
                    "url": element_dict.get("url"),
                    "chainlitKey": element_dict.get("chainlitKey"),
                    "objectKey": element_dict.get("objectKey"),
                    "size": element_dict.get("size"),
                    "language": element_dict.get("language"),
                },
            }
            self.container.upsert_item(doc)
        except Exception as e:
            logger.error(f"Error creating element in Cosmos: {e}")

    async def get_element(
        self, thread_id: str, element_id: str
    ) -> Optional["ElementDict"]:
        try:
            doc_id = f"element_{element_id}"
            doc = self.container.read_item(
                item=doc_id, partition_key=doc_id
            )
            data = doc.get("element_data")
            if not data:
                return None
            return {
                "id": data["id"],
                "threadId": data.get("threadId"),
                "type": data.get("type", "file"),
                "name": data.get("name", ""),
                "display": data.get("display", "inline"),
                "mime": data.get("mime"),
                "forId": data.get("forId"),
                "url": data.get("url"),
                "chainlitKey": data.get("chainlitKey"),
                "objectKey": data.get("objectKey"),
                "size": data.get("size"),
                "language": data.get("language"),
            }
        except CosmosHttpResponseError as e:
            if e.status_code == 404:
                return None
            logger.error(f"Error getting element from Cosmos: {e}")
            return None
        except Exception as e:
            logger.error(f"Error getting element from Cosmos: {e}")
            return None

    async def delete_element(
        self, element_id: str, thread_id: Optional[str] = None
    ):
        logger.warning("delete_element is not implemented in this POC.")

    async def build_debug_url(self) -> str:
        return ""

    async def close(self) -> None:
        # The Cosmos client is reused throughout the app's lifecycle
        # and is closed by the process on exit.
        return None

    async def get_favorite_steps(self, user_id: str) -> List["StepDict"]:
        return []
