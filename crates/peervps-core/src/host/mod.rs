//! Host (provider) surface: what a desktop client needs on top of the agent API.
//!
//! The REST API in [`crate::api`] is the node's agent contract: offers, the
//! instance lifecycle, console, access, account and peers. A provider-facing
//! dashboard also needs to see the machine it runs on and to shape what it
//! rents out, which is what this module adds:
//!
//! | method | path                                  | purpose                                  |
//! |--------|---------------------------------------|------------------------------------------|
//! | GET    | `/v1/host`                            | telemetry, allocation, guests, earnings  |
//! | PUT    | `/v1/host/allocation`                 | change the rentable budget and price     |
//! | POST   | `/v1/account/top-up`                  | simulated card top-up, via the webhook verifier |
//! | GET    | `/v1/images`                          | installed guest images + catalog         |
//! | POST   | `/v1/images/{name}/pull`              | download a catalog image in the background |
//! | POST   | `/v1/images/import`                   | copy an ISO/qcow2 from the node's disk    |
//! | GET    | `/v1/failover`                        | overlay topology and standby state        |
//! | POST   | `/v1/failover/peers/{id}/kill`        | stop a peer's heartbeats                  |
//! | POST   | `/v1/failover/peers/{id}/restore`     | bring it back                             |
//! | GET    | `/v1/events`                          | server-sent events from the node bus      |
//!
//! Everything here stays a thin layer over [`Node`]: no virtualization,
//! networking or billing rule lives in this module.

mod api;
mod images;
mod metrics;
mod tls;
mod topology;

pub use api::router;
pub use images::{Download, ImageStore, Images};
pub use metrics::host_mem_mib;
pub use tls::{TlsIdentity, default_data_dir};
pub use topology::{DEMO_VIP, DemoTopology, PEERS, Topology, TopologyNode};

use std::path::PathBuf;
use std::sync::Arc;

use serde::{Deserialize, Serialize};
use tokio::sync::Mutex;

use crate::api::market::Offer;
use crate::billing::CollateralState;
use crate::billing::MICROS_PER_CREDIT;
use crate::billing::payments::{self, WebhookOutcome};
use crate::node::Node;
use crate::storage::now_secs;
use crate::virtualization::accel::AcceleratorKind;
use crate::virtualization::{HostBudget, VmRecord};
use crate::{Error, Result};

/// Id of the offer that describes this machine to the marketplace.
pub const LOCAL_OFFER: &str = "this-machine";

/// What the provider chose to rent out (the host dashboard's sliders).
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostAllocation {
    pub max_cores: u32,
    pub max_mem_mib: u64,
    pub max_disk_gib: u64,
    pub gpu_enabled: bool,
    /// Asking price, µcredits per vCPU-second.
    pub price_per_core_sec: i64,
}

impl HostAllocation {
    pub fn budget(&self) -> HostBudget {
        HostBudget { cores: (0..self.max_cores).collect(), mem_mib: self.max_mem_mib, disk_gib: self.max_disk_gib }
    }

    /// Start by offering half the machine, with a GPU slice for guests that ask for one.
    pub fn default_for(host_cores: u32, host_mem_mib: u64) -> Self {
        Self {
            max_cores: (host_cores / 2).max(2),
            max_mem_mib: (host_mem_mib / 2).max(4096),
            max_disk_gib: 100,
            gpu_enabled: true,
            price_per_core_sec: 150,
        }
    }

    fn validate(&self) -> Result<()> {
        if self.max_cores == 0 || self.max_mem_mib < 512 || self.max_disk_gib == 0 {
            return Err(Error::Invalid("allocate at least 1 core, 512 MiB and 1 GiB".into()));
        }
        Ok(())
    }
}

/// The Host view's snapshot: telemetry, allocation, guests and money.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HostSnapshot {
    pub allocation: HostAllocation,
    pub host_cores: u32,
    pub host_mem_mib: u64,
    pub free_cores: usize,
    pub free_mem_mib: u64,
    pub free_disk_gib: u64,
    pub vms: Vec<VmRecord>,
    pub collateral: CollateralState,
    pub earnings: i64,
    pub hypervisor: &'static str,
    /// Why guests are simulated instead of real VMs, when that happens.
    pub hypervisor_note: Option<String>,
}

/// Provider-side state a desktop client drives: the allocation, the image
/// directory, the failover demo topology and this machine's telemetry.
#[derive(Debug)]
pub struct Host {
    pub node: Node,
    /// Account that rents through this app.
    pub renter: String,
    pub allocation: Mutex<HostAllocation>,
    pub images: ImageStore,
    pub hypervisor_note: Option<String>,
    topology: Arc<DemoTopology>,
}

impl Host {
    pub fn new(node: Node, images_dir: PathBuf, renter: String, hypervisor_note: Option<String>) -> Result<Arc<Self>> {
        std::fs::create_dir_all(&images_dir)?;
        let allocation = HostAllocation::default_for(host_cores(), host_mem_mib());
        let topology = Arc::new(DemoTopology::new(node.clone()));
        Ok(Arc::new(Self {
            node,
            renter,
            allocation: Mutex::new(allocation),
            images: ImageStore::new(images_dir),
            hypervisor_note,
            topology,
        }))
    }

    pub fn provider(&self) -> &str {
        &self.node.config.node_id
    }

    /// Apply the starting allocation, publish this machine's offer and start
    /// the telemetry sampler and failover heartbeat loop.
    pub async fn start(self: &Arc<Self>) -> Result<()> {
        let allocation = self.allocation.lock().await.clone();
        self.node.provisioner.set_budget(allocation.budget()).await?;
        self.publish_offer(&allocation).await;
        tokio::spawn(self.topology.clone().run());
        tokio::spawn(metrics::run(self.node.clone(), self.provider().to_owned()));
        Ok(())
    }

    pub async fn snapshot(&self) -> Result<HostSnapshot> {
        let (free_cores, free_mem_mib, free_disk_gib) = self.node.provisioner.free().await;
        Ok(HostSnapshot {
            allocation: self.allocation.lock().await.clone(),
            host_cores: host_cores(),
            host_mem_mib: host_mem_mib(),
            free_cores,
            free_mem_mib,
            free_disk_gib,
            vms: self.node.provisioner.list().await,
            collateral: self.node.collateral.state(self.provider()).await?,
            earnings: self.node.ledger.balance(self.provider()).await?,
            hypervisor: self.node.provisioner.hypervisor().name(),
            hypervisor_note: self.hypervisor_note.clone(),
        })
    }

    pub async fn set_allocation(&self, allocation: HostAllocation) -> Result<HostAllocation> {
        allocation.validate()?;
        self.node.provisioner.set_budget(allocation.budget()).await?;
        self.publish_offer(&allocation).await;
        *self.allocation.lock().await = allocation.clone();
        Ok(allocation)
    }

    pub async fn publish_offer(&self, allocation: &HostAllocation) {
        let collateral = self.node.collateral.state(self.provider()).await.map(|c| c.locked).unwrap_or(0);
        self.node
            .publish_offer(Offer {
                id: LOCAL_OFFER.into(),
                provider: self.provider().to_owned(),
                region: "local".into(),
                vcpus: allocation.max_cores,
                mem_mib: allocation.max_mem_mib,
                disk_gib: allocation.max_disk_gib,
                accelerator: if allocation.gpu_enabled { AcceleratorKind::Gpu } else { AcceleratorKind::None },
                accelerator_model: allocation.gpu_enabled.then(|| "Simulated GPU (¼ slices)".to_owned()),
                vram_mib: if allocation.gpu_enabled { 24 * 1024 } else { 0 },
                price_per_sec: allocation.price_per_core_sec * i64::from(allocation.max_cores.max(1)),
                sla_pct: 100.0,
                confidential: false,
                collateral_locked: collateral,
            })
            .await;
    }

    /// Simulated card top-up: build the gateway's signed webhook and feed it
    /// through the same verifier the public `/v1/webhooks/{gateway}` route uses.
    pub async fn top_up(&self, account: &str, amount: i64) -> Result<WebhookOutcome> {
        if amount <= 0 {
            return Err(Error::Invalid("top up a positive amount of µcredits".into()));
        }
        let body = serde_json::json!({
            "id": format!(
                "evt_desktop_{}",
                std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .map(|d| d.as_nanos())
                    .unwrap_or_default()
            ),
            "account": account,
            "amount": amount,
        })
        .to_string();
        let sig = self.node.webhooks.sign(body.as_bytes(), now_secs());
        payments::handle_top_up(&self.node.ledger, &self.node.webhooks, "desktop-sim", &sig, body.as_bytes()).await
    }

    pub async fn topology(&self) -> Topology {
        self.topology.topology().await
    }

    pub async fn set_peer_alive(&self, peer: &str, alive: bool) -> Result<Topology> {
        if !self.topology.set_alive(peer, alive).await {
            return Err(Error::NotFound(format!("peer {peer}")));
        }
        Ok(self.topology.topology().await)
    }
}

/// Cores this machine can run guests on.
pub fn host_cores() -> u32 {
    std::thread::available_parallelism().map(|n| n.get() as u32).unwrap_or(1)
}

/// Credits in a top-up shortcut, in µcredits.
pub const CREDIT: i64 = MICROS_PER_CREDIT;

/// Where a relayed dashboard client should be forwarded: the node's own HTTPS
/// listener. A wildcard bind has no dialable address of its own, so it is
/// reached over loopback of the same family; anything else is dialled as bound.
pub fn relay_forward_addr(listen: std::net::SocketAddr) -> std::net::SocketAddr {
    use std::net::{Ipv4Addr, Ipv6Addr, SocketAddr};
    let ip = match listen.ip() {
        ip if ip.is_unspecified() && listen.is_ipv6() => Ipv6Addr::LOCALHOST.into(),
        ip if ip.is_unspecified() => Ipv4Addr::LOCALHOST.into(),
        ip => ip,
    };
    SocketAddr::new(ip, listen.port())
}

#[cfg(test)]
mod forward_tests {
    use super::relay_forward_addr;
    use std::net::SocketAddr;

    #[test]
    fn a_wildcard_listen_is_reached_over_loopback() {
        assert_eq!(
            relay_forward_addr("0.0.0.0:7070".parse::<SocketAddr>().expect("addr")).to_string(),
            "127.0.0.1:7070"
        );
        assert_eq!(relay_forward_addr("[::]:7070".parse::<SocketAddr>().expect("addr")).to_string(), "[::1]:7070");
    }

    #[test]
    fn a_specific_listen_is_dialled_as_bound() {
        assert_eq!(
            relay_forward_addr("192.168.1.20:7070".parse::<SocketAddr>().expect("addr")).to_string(),
            "192.168.1.20:7070"
        );
        assert_eq!(relay_forward_addr("[::1]:7070".parse::<SocketAddr>().expect("addr")).to_string(), "[::1]:7070");
    }
}
