/**
 * ====================================================================
 * GOOGLE APPS SCRIPT - JEMBATAN UPLOAD GOOGLE DRIVE UNTUK NEO JADWAL
 * ====================================================================
 * Script ini HANYA menerima upload file tugas dan menyimpannya di Google Drive.
 * Setiap upload diverifikasi oleh Supabase. Script ini tidak membaca atau
 * menulis Google Sheets; data jadwal, izin dan badal dikelola di Supabase.
 *
 * CARA MEMPERBARUI:
 * 1. Buka project Apps Script yang sudah ada, ganti seluruh isi Code.gs, lalu simpan.
 * 2. Pastikan Script Properties berisi SUPABASE_URL dan SUPABASE_PUBLISHABLE_KEY
 *    (TASK_DRIVE_FOLDER_ID opsional). Jangan pernah mengisi service-role/secret key.
 * 3. Terapkan (Deploy) -> Kelola penerapan -> Edit penerapan yang SUDAH ADA ->
 *    Versi baru. URL tetap sama. Jalankan sebagai: Saya. Akses: Siapa saja.
 * 4. Arsipkan semua penerapan lama; URL lama tetap menjalankan kode lama.
 */

/**
 * Endpoint GET: ditutup. URL ini publik, jadi jangan pernah mengembalikan data di sini.
 * Status harus tetap "error": alat migrasi menghapus baris Supabase yang tidak ada di
 * sumber, sehingga respons "success" tanpa data tidak aman.
 */
function doGet() {
  return ContentService.createTextOutput(JSON.stringify({
    status: "error",
    message: "Pembacaan Google Sheets sudah ditutup. Data dikelola melalui Supabase."
  })).setMimeType(ContentService.MimeType.JSON);
}

/**
 * Endpoint POST: hanya jembatan upload file tugas ke Google Drive (diverifikasi Supabase).
 * Tidak membaca atau menulis Google Sheets.
 */
function doPost(e) {
  try {
    const postData = JSON.parse(e.postData.contents);
    
    // Only the two Drive upload actions below are supported.
    if (postData && typeof postData === "object" && !Array.isArray(postData) && postData.action) {
      // V3.12.4 public teacher-owned task upload. This branch does NOT open the
      // spreadsheet; Apps Script acts only as an authenticated Drive bridge.
      if (postData.action === "upload_leave_task_file") {
        const props = PropertiesService.getScriptProperties();
        const supabaseUrl = String(props.getProperty("SUPABASE_URL") || "").replace(/\/$/, "");
        const supabaseApiKey = String(props.getProperty("SUPABASE_PUBLISHABLE_KEY") || props.getProperty("SUPABASE_ANON_KEY") || "");
        if (!supabaseUrl || !supabaseApiKey) throw new Error("Drive Bridge belum dikonfigurasi. Isi SUPABASE_URL dan SUPABASE_PUBLISHABLE_KEY (atau SUPABASE_ANON_KEY legacy) di Script Properties.");

        const requestCode = String(postData.request_code || "").trim();
        const uploadToken = String(postData.upload_token || "").trim();
        const period = Number(postData.period);
        if (!requestCode || !uploadToken || !period) throw new Error("Kode pengajuan, token upload, dan JP wajib tersedia.");

        const authHeaders = { apikey: supabaseApiKey };
        // New sb_publishable_* keys are API keys, not JWT bearer tokens. Legacy
        // anon JWT keys may still be used as both apikey and Bearer.
        if (!supabaseApiKey.startsWith("sb_publishable_")) {
          authHeaders.Authorization = "Bearer " + supabaseApiKey;
        }
        const validateResp = UrlFetchApp.fetch(supabaseUrl + "/rest/v1/rpc/ejadwal_validate_public_task_upload", {
          method: "post",
          contentType: "application/json",
          headers: authHeaders,
          payload: JSON.stringify({ p_request_code: requestCode, p_upload_token: uploadToken, p_period: period }),
          muteHttpExceptions: true
        });
        if (validateResp.getResponseCode() < 200 || validateResp.getResponseCode() >= 300 || String(validateResp.getContentText()).trim() !== "true") {
          throw new Error("Upload ditolak: token tugas tidak valid, kedaluwarsa, atau pengajuan sudah diproses.");
        }

        const fileName = String(postData.file_name || "lampiran").replace(/[\\/:*?"<>|]/g, "_");
        const mimeType = String(postData.mime_type || "application/octet-stream");
        const bytes = Utilities.base64Decode(String(postData.base64 || ""));
        if (!bytes || bytes.length === 0) throw new Error("File kosong.");
        if (bytes.length > 10 * 1024 * 1024) throw new Error("Ukuran file maksimal 10 MB.");

        let folder;
        const configuredFolderId = props.getProperty("TASK_DRIVE_FOLDER_ID");
        if (configuredFolderId) folder = DriveApp.getFolderById(configuredFolderId);
        else {
          const matches = DriveApp.getFoldersByName("E-Jadwal Tugas Badal");
          folder = matches.hasNext() ? matches.next() : DriveApp.createFolder("E-Jadwal Tugas Badal");
        }
        const monthFolderName = String(postData.schedule_date || "Tanpa Tanggal").slice(0, 7);
        const monthMatches = folder.getFoldersByName(monthFolderName);
        const targetFolder = monthMatches.hasNext() ? monthMatches.next() : folder.createFolder(monthFolderName);
        const file = targetFolder.createFile(Utilities.newBlob(bytes, mimeType, fileName));

        const attachResp = UrlFetchApp.fetch(supabaseUrl + "/rest/v1/rpc/ejadwal_attach_public_leave_task_file", {
          method: "post",
          contentType: "application/json",
          headers: authHeaders,
          payload: JSON.stringify({
            p_request_code: requestCode,
            p_upload_token: uploadToken,
            p_period: period,
            p_url: file.getUrl(),
            p_drive_file_id: file.getId(),
            p_file_name: file.getName(),
            p_mime_type: mimeType
          }),
          muteHttpExceptions: true
        });
        if (attachResp.getResponseCode() < 200 || attachResp.getResponseCode() >= 300) {
          try { file.setTrashed(true); } catch (cleanupError) {}
          throw new Error("File berhasil dibuat tetapi gagal ditautkan ke pengajuan; file dibatalkan. " + attachResp.getContentText());
        }
        let attachData = {};
        try { attachData = JSON.parse(attachResp.getContentText() || "{}"); } catch (e) {}

        return ContentService.createTextOutput(JSON.stringify({
          status: "success",
          resource_id: attachData.resource_id || "",
          drive_file_id: file.getId(),
          url: file.getUrl(),
          file_name: file.getName(),
          mime_type: mimeType
        })).setMimeType(ContentService.MimeType.JSON);
      }

      if (postData.action === "upload_task_file") {
        const props = PropertiesService.getScriptProperties();
        const supabaseUrl = props.getProperty("SUPABASE_URL");
        const supabaseApiKey = props.getProperty("SUPABASE_PUBLISHABLE_KEY") || props.getProperty("SUPABASE_ANON_KEY");
        if (!supabaseUrl || !supabaseApiKey) throw new Error("Drive Bridge belum dikonfigurasi. Isi Script Properties SUPABASE_URL dan SUPABASE_PUBLISHABLE_KEY (atau SUPABASE_ANON_KEY legacy).");
        const token = String(postData.auth_token || "").trim();
        if (!token) throw new Error("Supabase access token diperlukan.");
        const staffResp = UrlFetchApp.fetch(supabaseUrl.replace(/\/$/, "") + "/rest/v1/rpc/current_user_is_staff", {
          method: "post",
          contentType: "application/json",
          headers: { apikey: supabaseApiKey, Authorization: "Bearer " + token },
          payload: "{}", muteHttpExceptions: true
        });
        if (staffResp.getResponseCode() < 200 || staffResp.getResponseCode() >= 300 || String(staffResp.getContentText()).trim() !== "true") {
          throw new Error("Upload Drive ditolak: role Supabase staff diperlukan.");
        }
        const fileName = String(postData.file_name || "lampiran").replace(/[\\/:*?"<>|]/g, "_");
        const mimeType = String(postData.mime_type || "application/octet-stream");
        const bytes = Utilities.base64Decode(String(postData.base64 || ""));
        if (!bytes || bytes.length === 0) throw new Error("File kosong.");
        if (bytes.length > 10 * 1024 * 1024) throw new Error("Ukuran file maksimal 10 MB.");
        let folder;
        const configuredFolderId = props.getProperty("TASK_DRIVE_FOLDER_ID");
        if (configuredFolderId) folder = DriveApp.getFolderById(configuredFolderId);
        else {
          const matches = DriveApp.getFoldersByName("E-Jadwal Tugas Badal");
          folder = matches.hasNext() ? matches.next() : DriveApp.createFolder("E-Jadwal Tugas Badal");
        }
        const monthFolderName = String(postData.schedule_date || "Tanpa Tanggal").slice(0, 7);
        const monthMatches = folder.getFoldersByName(monthFolderName);
        const targetFolder = monthMatches.hasNext() ? monthMatches.next() : folder.createFolder(monthFolderName);
        const file = targetFolder.createFile(Utilities.newBlob(bytes, mimeType, fileName));
        return ContentService.createTextOutput(JSON.stringify({
          status: "success", drive_file_id: file.getId(), url: file.getUrl(), file_name: file.getName(), mime_type: mimeType
        })).setMimeType(ContentService.MimeType.JSON);
      }
    }

    // Google Sheets is no longer writable through this public URL. Leave and badal
    // records are written only by the role-checked Supabase RPCs.
    throw new Error("Aksi tidak didukung. Data izin dan badal dikelola melalui Supabase.");

  } catch (error) {
    return ContentService.createTextOutput(JSON.stringify({
      status: "error",
      message: error.toString()
    })).setMimeType(ContentService.MimeType.JSON);
  }
}
