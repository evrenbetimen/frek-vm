//! HTTP routes for the host surface, mounted next to the agent API.

use std::convert::Infallible;
use std::sync::Arc;
use std::time::Duration;

use axum::extract::{FromRequestParts, Path, State};
use axum::http::request::Parts;
use axum::response::sse::{Event, KeepAlive, Sse};
use axum::routing::{get, post, put};
use axum::{Json, Router};
use serde::Deserialize;
use serde_json::json;
use tokio_stream::StreamExt;
use tokio_stream::wrappers::BroadcastStream;

use super::{Host, HostAllocation, HostSnapshot, Images, Topology};
use crate::NodeEvent;
use crate::api::{ApiError, Caller};
use crate::billing::payments::WebhookOutcome;

impl FromRequestParts<Arc<Host>> for Caller {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, host: &Arc<Host>) -> Result<Self, Self::Rejection> {
        let key = parts
            .headers
            .get(axum::http::header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.strip_prefix("Bearer "))
            .ok_or_else(|| crate::Error::Unauthorized("missing bearer token".into()))?;
        Ok(Caller(host.node.authenticate(key).await?))
    }
}

pub fn router(host: Arc<Host>) -> Router {
    Router::new()
        .route("/v1/host", get(snapshot))
        .route("/v1/host/allocation", put(set_allocation))
        .route("/v1/account/top-up", post(top_up))
        .route("/v1/images", get(list_images))
        .route("/v1/images/import", post(import_image))
        .route("/v1/images/{name}/pull", post(pull_image))
        .route("/v1/failover", get(topology))
        .route("/v1/failover/peers/{id}/kill", post(kill_peer))
        .route("/v1/failover/peers/{id}/restore", post(restore_peer))
        .route("/v1/events", get(events))
        .with_state(host)
}

async fn snapshot(State(host): State<Arc<Host>>, Caller(_): Caller) -> Result<Json<HostSnapshot>, ApiError> {
    Ok(Json(host.snapshot().await?))
}

async fn set_allocation(
    State(host): State<Arc<Host>>,
    Caller(_): Caller,
    Json(allocation): Json<HostAllocation>,
) -> Result<Json<HostAllocation>, ApiError> {
    Ok(Json(host.set_allocation(allocation).await?))
}

#[derive(Debug, Deserialize)]
struct TopUp {
    /// µcredits; 1 credit = 1_000_000.
    amount: i64,
}

async fn top_up(
    State(host): State<Arc<Host>>,
    Caller(who): Caller,
    Json(req): Json<TopUp>,
) -> Result<Json<WebhookOutcome>, ApiError> {
    Ok(Json(host.top_up(&who, req.amount).await?))
}

async fn list_images(State(host): State<Arc<Host>>, Caller(_): Caller) -> Result<Json<Images>, ApiError> {
    Ok(Json(host.images.list().await?))
}

async fn pull_image(
    State(host): State<Arc<Host>>,
    Caller(_): Caller,
    Path(name): Path<String>,
) -> Result<Json<serde_json::Value>, ApiError> {
    host.images.pull(&name).await?;
    Ok(Json(json!({ "pulling": name })))
}

#[derive(Debug, Deserialize)]
struct Import {
    /// Absolute path to a `.iso` or `.qcow2` file on the node's filesystem.
    path: String,
}

async fn import_image(
    State(host): State<Arc<Host>>,
    Caller(_): Caller,
    Json(req): Json<Import>,
) -> Result<Json<serde_json::Value>, ApiError> {
    let name = host.images.import(std::path::Path::new(&req.path)).await?;
    Ok(Json(json!({ "importing": name })))
}

async fn topology(State(host): State<Arc<Host>>, Caller(_): Caller) -> Json<Topology> {
    Json(host.topology().await)
}

async fn kill_peer(
    State(host): State<Arc<Host>>,
    Caller(_): Caller,
    Path(peer): Path<String>,
) -> Result<Json<Topology>, ApiError> {
    Ok(Json(host.set_peer_alive(&peer, false).await?))
}

async fn restore_peer(
    State(host): State<Arc<Host>>,
    Caller(_): Caller,
    Path(peer): Path<String>,
) -> Result<Json<Topology>, ApiError> {
    Ok(Json(host.set_peer_alive(&peer, true).await?))
}

/// Server-sent events from the node's event bus, one `data:` frame per event.
///
/// Metrics arrive at 4 Hz; the rest are discrete lifecycle facts. A client that
/// falls behind loses its own oldest events, exactly like an in-process
/// subscriber, and keeps streaming.
async fn events(
    State(host): State<Arc<Host>>,
    Caller(_): Caller,
) -> Sse<impl tokio_stream::Stream<Item = Result<Event, Infallible>>> {
    let rx = host.node.events.subscribe();
    let stream = BroadcastStream::new(rx).filter_map(|msg| {
        let event = msg.ok()?;
        let name = event_name(&event);
        let data = serde_json::to_string(&event).ok()?;
        Some(Ok(Event::default().event(name).data(data)))
    });
    Sse::new(stream).keep_alive(KeepAlive::new().interval(Duration::from_secs(15)).text("keep-alive"))
}

fn event_name(event: &NodeEvent) -> &'static str {
    match event {
        NodeEvent::Metrics(_) => "metrics",
        NodeEvent::Balance { .. } => "balance",
        NodeEvent::VmState { .. } => "vmState",
        NodeEvent::RouteChanged { .. } => "routeChanged",
        NodeEvent::Failover(_) => "failover",
        NodeEvent::Slashed { .. } => "slashed",
    }
}

#[cfg(test)]
mod tests {
    use axum::body::Body;
    use axum::http::{Request, StatusCode};
    use tower::ServiceExt;

    use super::*;
    use crate::Node;

    async fn host() -> Arc<Host> {
        let (node, _key) = Node::demo().await.expect("demo node");
        let dir = std::env::temp_dir().join(format!("peervps-host-test-{}", std::process::id()));
        Host::new(node, dir, "demo-agent".into(), None).expect("host")
    }

    async fn call(app: &Router, req: Request<Body>) -> (StatusCode, serde_json::Value) {
        let resp = app.clone().oneshot(req).await.expect("response");
        let status = resp.status();
        let bytes = axum::body::to_bytes(resp.into_body(), 1 << 20).await.expect("body");
        (status, serde_json::from_slice(&bytes).unwrap_or(serde_json::Value::Null))
    }

    const BEARER: &str = "Bearer pvps_demo_key";

    #[tokio::test]
    async fn host_surface_round_trip() {
        let host = host().await;
        let app = router(host.clone());

        let (s, _) = call(&app, Request::get("/v1/host").body(Body::empty()).expect("req")).await;
        assert_eq!(s, StatusCode::UNAUTHORIZED);

        let (s, snap) =
            call(&app, Request::get("/v1/host").header("authorization", BEARER).body(Body::empty()).expect("req"))
                .await;
        assert_eq!(s, StatusCode::OK, "{snap}");
        assert!(snap["hostCores"].as_u64().expect("cores") >= 1);
        assert_eq!(snap["allocation"]["pricePerCoreSec"], 150);

        let body =
            json!({ "maxCores": 2, "maxMemMib": 2048, "maxDiskGib": 20, "gpuEnabled": false, "pricePerCoreSec": 90 });
        let (s, alloc) = call(
            &app,
            Request::put("/v1/host/allocation")
                .header("authorization", BEARER)
                .header("content-type", "application/json")
                .body(Body::from(body.to_string()))
                .expect("req"),
        )
        .await;
        assert_eq!(s, StatusCode::OK, "{alloc}");
        assert_eq!(alloc["maxCores"], 2);

        let (s, images) =
            call(&app, Request::get("/v1/images").header("authorization", BEARER).body(Body::empty()).expect("req"))
                .await;
        assert_eq!(s, StatusCode::OK);
        assert_eq!(images["catalog"].as_array().map(Vec::len), Some(3));

        let (s, topo) =
            call(&app, Request::get("/v1/failover").header("authorization", BEARER).body(Body::empty()).expect("req"))
                .await;
        assert_eq!(s, StatusCode::OK);
        assert_eq!(topo["virtualIp"], "10.147.0.200");
        assert_eq!(topo["nodes"].as_array().expect("nodes").len(), 3);

        let (s, killed) = call(
            &app,
            Request::post("/v1/failover/peers/host-b/kill")
                .header("authorization", BEARER)
                .body(Body::empty())
                .expect("req"),
        )
        .await;
        assert_eq!(s, StatusCode::OK, "{killed}");
        assert_eq!(killed["nodes"][1]["alive"], false);

        let (s, out) = call(
            &app,
            Request::post("/v1/account/top-up")
                .header("authorization", BEARER)
                .header("content-type", "application/json")
                .body(Body::from(r#"{"amount":1000000}"#))
                .expect("req"),
        )
        .await;
        assert_eq!(s, StatusCode::OK, "{out}");
        assert!(out["credited"]["balance"].as_i64().expect("balance") > 0);
    }
}
