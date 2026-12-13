//! Opt-in TLS for remote (mobile) clients.
//!
//! A node that only serves loopback needs no certificates. The moment it
//! listens on another interface the bearer token would otherwise cross the
//! network in clear text, so `peervps serve` refuses a non-loopback listen
//! unless TLS is on.
//!
//! The certificate is generated once per data directory (a self-signed leaf
//! for this machine) and its SHA-256 fingerprint is printed in the pairing
//! link. Clients pin that fingerprint, which is what makes a self-signed
//! certificate safe here: the pairing link is the trust anchor, not a public
//! CA.

use std::path::{Path, PathBuf};

use sha2::{Digest, Sha256};

use crate::{Error, Result};

/// PEM material plus the fingerprint a client pins.
#[derive(Debug, Clone)]
pub struct TlsIdentity {
    pub cert_pem: String,
    pub key_pem: String,
    /// `sha256:<hex>` over the DER certificate.
    pub fingerprint: String,
}

impl TlsIdentity {
    /// Load the certificate from `dir`, generating it on first use.
    pub fn load_or_create(dir: &Path) -> Result<Self> {
        let cert_path = dir.join("tls-cert.pem");
        let key_path = dir.join("tls-key.pem");
        let fp_path = dir.join("tls-fingerprint.txt");
        if cert_path.is_file() && key_path.is_file() && fp_path.is_file() {
            let cert_pem = std::fs::read_to_string(&cert_path)?;
            let key_pem = std::fs::read_to_string(&key_path)?;
            let fingerprint = std::fs::read_to_string(&fp_path)?.trim().to_owned();
            if fingerprint.starts_with("sha256:") {
                return Ok(Self { cert_pem, key_pem, fingerprint });
            }
        }
        let generated = generate()?;
        std::fs::create_dir_all(dir)?;
        write_private(&cert_path, &generated.cert_pem)?;
        write_private(&key_path, &generated.key_pem)?;
        std::fs::write(&fp_path, format!("{}\n", generated.fingerprint))?;
        Ok(generated)
    }
}

fn write_private(path: &Path, contents: &str) -> Result<()> {
    use std::io::Write as _;
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        options.mode(0o600);
    }
    let mut file = options.open(path)?;
    file.write_all(contents.as_bytes())?;
    Ok(())
}

fn generate() -> Result<TlsIdentity> {
    let names = vec!["localhost".to_owned(), hostname()];
    let certified = rcgen::generate_simple_self_signed(names)
        .map_err(|e| Error::Unsupported(format!("could not generate a TLS certificate: {e}")))?;
    let cert_pem = certified.cert.pem();
    let key_pem = certified.signing_key.serialize_pem();
    let der = certified.cert.der();
    let digest = Sha256::digest(der.as_ref());
    Ok(TlsIdentity { cert_pem, key_pem, fingerprint: format!("sha256:{}", hex_encode(&digest)) })
}

fn hex_encode(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn hostname() -> String {
    std::env::var("HOSTNAME")
        .or_else(|_| std::env::var("COMPUTERNAME"))
        .ok()
        .filter(|h| !h.is_empty())
        .unwrap_or_else(|| "peervps.local".into())
}

/// A data directory for a node that was started without one: the per-user
/// application data directory, matching the CLI and desktop app.
pub fn default_data_dir() -> PathBuf {
    let home = || std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    if cfg!(windows) {
        std::env::var_os("LOCALAPPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join("PeerVPS")
    } else if cfg!(target_os = "macos") {
        home().join("Library/Application Support/PeerVPS")
    } else {
        std::env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home().join(".local/share"))
            .join("peervps")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generates_and_reloads_a_stable_identity() {
        let dir = std::env::temp_dir().join(format!("peervps-tls-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let first = TlsIdentity::load_or_create(&dir).expect("generate");
        assert!(first.fingerprint.starts_with("sha256:"));
        assert!(first.cert_pem.contains("BEGIN CERTIFICATE"));
        let second = TlsIdentity::load_or_create(&dir).expect("reload");
        assert_eq!(first.fingerprint, second.fingerprint);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
