//! Guest image management for the Host view: what is installed, what can be
//! downloaded, background downloads with progress a client polls, and imports
//! of the provider's own ISOs and disks (a Windows installer, for example).

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use serde::Serialize;
use tokio::sync::Mutex;

use crate::virtualization::images::{self, CATALOG, CatalogImage, LocalImage};
use crate::{Error, Result};

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Download {
    done: u64,
    total: Option<u64>,
    error: Option<String>,
    /// A local file being copied in rather than a download.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    import: bool,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Images {
    pub dir: PathBuf,
    pub installed: Vec<LocalImage>,
    pub catalog: &'static [CatalogImage],
    pub downloads: HashMap<String, Download>,
}

#[derive(Debug)]
pub struct ImageStore {
    dir: PathBuf,
    http: reqwest::Client,
    downloads: Arc<Mutex<HashMap<String, Download>>>,
}

impl ImageStore {
    pub fn new(dir: PathBuf) -> Self {
        Self { dir, http: reqwest::Client::new(), downloads: Arc::default() }
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    pub async fn list(&self) -> Result<Images> {
        Ok(Images {
            dir: self.dir.clone(),
            installed: images::list(&self.dir)?,
            catalog: CATALOG,
            downloads: self.downloads.lock().await.clone(),
        })
    }

    /// Start downloading a catalog image; progress shows up in [`Self::list`].
    pub async fn pull(&self, name: &str) -> Result<()> {
        if CatalogImage::get(name).is_none() {
            return Err(Error::NotFound(format!("no catalog image {name:?}")));
        }
        {
            let mut downloads = self.downloads.lock().await;
            if downloads.get(name).is_some_and(|d| d.error.is_none()) {
                return Ok(()); // already running
            }
            downloads.insert(name.to_owned(), Download::default());
        }
        let (dir, http, downloads) = (self.dir.clone(), self.http.clone(), self.downloads.clone());
        let name = name.to_owned();
        tokio::spawn(async move {
            let progress = {
                let (downloads, name) = (downloads.clone(), name.clone());
                move |done, total| {
                    // try_lock: never stall the download on a client poll.
                    if let Ok(mut d) = downloads.try_lock() {
                        d.insert(name.clone(), Download { done, total, ..Download::default() });
                    }
                }
            };
            let result = images::pull(&http, &dir, &name, progress).await;
            let mut d = downloads.lock().await;
            match result {
                Ok(_) => {
                    d.remove(&name);
                }
                Err(e) => {
                    tracing::warn!(image = %name, error = %e, "image download failed");
                    d.insert(name, Download { error: Some(e.to_string()), ..Download::default() });
                }
            }
        });
        Ok(())
    }

    /// Copy an ISO or qcow2 file into the image directory in the background.
    /// Returns the new image's name.
    pub async fn import(&self, src: &Path) -> Result<String> {
        let name = images::name_from_file(src);
        images::validate_name(&name)?;
        {
            let mut downloads = self.downloads.lock().await;
            if downloads.get(&name).is_some_and(|d| d.error.is_none()) {
                return Ok(name); // already copying
            }
            let total = std::fs::metadata(src).ok().map(|m| m.len());
            downloads.insert(name.clone(), Download { total, import: true, ..Download::default() });
        }
        let (dir, downloads) = (self.dir.clone(), self.downloads.clone());
        let task_name = name.clone();
        let src = src.to_owned();
        tokio::spawn(async move {
            let result = images::import(&dir, &src, Some(&task_name)).await;
            let mut d = downloads.lock().await;
            match result {
                Ok(_) => {
                    d.remove(&task_name);
                }
                Err(e) => {
                    tracing::warn!(image = %task_name, error = %e, "image import failed");
                    d.insert(task_name, Download { error: Some(e.to_string()), import: true, ..Download::default() });
                }
            }
        });
        Ok(name)
    }
}
