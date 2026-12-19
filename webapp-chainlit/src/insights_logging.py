import os
import logging
from dotenv import load_dotenv

from azure.monitor.opentelemetry.exporter import (
    AzureMonitorLogExporter,
    AzureMonitorMetricExporter,
    AzureMonitorTraceExporter,
)

from opentelemetry._logs import set_logger_provider
from opentelemetry.sdk._logs import LoggerProvider, LoggingHandler
from opentelemetry.sdk._logs.export import BatchLogRecordProcessor

from opentelemetry.sdk.resources import Resource
from opentelemetry.semconv.resource import ResourceAttributes

from opentelemetry.trace import set_tracer_provider
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor

from opentelemetry.metrics import set_meter_provider
from opentelemetry.sdk.metrics import MeterProvider
from opentelemetry.sdk.metrics.export import PeriodicExportingMetricReader
from opentelemetry.sdk.metrics.view import DropAggregation, View

# Load environment variables
load_dotenv(override=True)


def _get_connection_string() -> str | None:
    """Gets the Application Insights connection string from the environment."""
    return os.environ.get("APPLICATION_INSIGHTS_CONNECTION_STRING")


# Enriched resource for traceability
resource = Resource.create({
    ResourceAttributes.SERVICE_NAME: "agent-app",
    ResourceAttributes.SERVICE_NAMESPACE: "azure-ai-foundry",
    ResourceAttributes.SERVICE_INSTANCE_ID: os.getenv("HOSTNAME", "local")
})


def set_up_logging():
    conn_str = _get_connection_string()
    if not conn_str:
        logging.basicConfig(level=logging.INFO)
        return
    exporter = AzureMonitorLogExporter(connection_string=conn_str)
    logger_provider = LoggerProvider(resource=resource)
    logger_provider.add_log_record_processor(BatchLogRecordProcessor(exporter))
    set_logger_provider(logger_provider)

    handler = LoggingHandler(logger_provider=logger_provider)
    handler.addFilter(logging.Filter("semantic_kernel"))
    logging.getLogger().addHandler(handler)
    logging.getLogger().setLevel(logging.INFO)


def set_up_tracing():
    conn_str = _get_connection_string()
    if not conn_str:
        return
    exporter = AzureMonitorTraceExporter(connection_string=conn_str)
    tracer_provider = TracerProvider(resource=resource)
    tracer_provider.add_span_processor(BatchSpanProcessor(exporter))
    set_tracer_provider(tracer_provider)


def set_up_metrics():
    try:
        exporter = AzureMonitorMetricExporter(
            connection_string=_get_connection_string()
        )

        meter_provider = MeterProvider(
            metric_readers=[
                PeriodicExportingMetricReader(exporter, export_interval_millis=5000)
            ],
            resource=resource,
            views=[
                View(instrument_name="*", aggregation=DropAggregation()),
                View(instrument_name="semantic_kernel*"),
            ],
        )

        # Try to set the meter_provider only if it is not defined yet
        set_meter_provider(meter_provider)

    except Exception as e:
        print(f"[WARNING] Could not set MeterProvider: {e}")