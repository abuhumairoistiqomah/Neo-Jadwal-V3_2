import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { sanitizeLegacyPayload } from "../infrastructure/migration/legacyMigration";

// Runs the real Code.gs against in-memory stand-ins for Google's services.
function loadScript(rpcAllowed = true) {
  const opened: string[] = [];
  const inserted: string[] = [];
  const writes: string[] = [];
  const rpcCalls: string[] = [];
  const files: string[] = [];
  const sheetData: Record<string, unknown[][]> = {
    "Master Guru": [["Nama Guru"], ["GURU UJI"]],
    akun: [["id", "password", "nama"], ["admin", "RAHASIA-UJI", "Admin Uji"]],
    Log_Izin: [["tanggal", "jamke", "guru_izin", "kelas"], ["2026-12-01", 1, "GURU UJI", "KELAS UJI"]],
  };
  const sheet = (name: string) => ({
    getLastRow: () => sheetData[name].length,
    getLastColumn: () => sheetData[name][0].length,
    getRange: () => ({ getValues: () => sheetData[name], setValue: () => writes.push(name) }),
    appendRow: (row: unknown[]) => { writes.push(name); sheetData[name].push(row); },
    deleteRow: () => writes.push(name),
  });
  const spreadsheet = {
    getSheetByName: (name: string) => { opened.push(name); return sheetData[name] ? sheet(name) : null; },
    insertSheet: (name: string) => { inserted.push(name); sheetData[name] = []; return sheet(name); },
  };
  const folder: Record<string, unknown> = {
    getFoldersByName: () => ({ hasNext: () => true, next: () => folder }),
    createFile: (blob: { name: string }) => {
      files.push(blob.name);
      return { getUrl: () => "https://drive.example/f", getId: () => "f1", getName: () => blob.name, setTrashed: () => {} };
    },
  };
  const context: Record<string, any> = {
    SpreadsheetApp: { getActiveSpreadsheet: () => spreadsheet },
    ContentService: { MimeType: { JSON: "json" }, createTextOutput: (text: string) => ({ setMimeType: () => text }) },
    PropertiesService: { getScriptProperties: () => ({ getProperty: (key: string) =>
      ({ SUPABASE_URL: "https://db.example", SUPABASE_PUBLISHABLE_KEY: "sb_publishable_test" } as Record<string, string>)[key] ?? null }) },
    UrlFetchApp: { fetch: (url: string) => {
      rpcCalls.push(url.split("/").pop()!);
      return { getResponseCode: () => 200, getContentText: () => url.includes("attach") ? '{"resource_id":"r1"}' : String(rpcAllowed) };
    } },
    Utilities: { base64Decode: (value: string) => [...Buffer.from(value, "base64")], newBlob: (_b: unknown, _m: string, name: string) => ({ name }) },
    DriveApp: { getFoldersByName: () => ({ hasNext: () => true, next: () => folder }) },
  };
  vm.createContext(context);
  vm.runInContext(readFileSync("Code.gs", "utf8"), context);
  const post = (body: unknown) => JSON.parse(context.doPost({ postData: { contents: JSON.stringify(body) } }));
  const get = (parameter: Record<string, string> = {}) => context.doGet({ parameter }) as string;
  return { post, get, opened, inserted, writes, rpcCalls, files };
}

test("security: public GET is closed and never opens the Spreadsheet", () => {
  for (const parameter of [{}, { migration: "1" }, { migration: "0" }]) {
    const script = loadScript();
    const text = script.get(parameter);
    assert.deepEqual(Object.keys(JSON.parse(text)).sort(), ["message", "status"]);
    assert.equal(JSON.parse(text).status, "error");
    assert.doesNotMatch(text, /RAHASIA-UJI|GURU UJI/);
    assert.deepEqual([script.opened, script.inserted, script.writes], [[], [], []]);
  }
});

test("security: old tools stop on the closed endpoint instead of seeing an empty Sheet", () => {
  const closed = JSON.parse(loadScript().get({ migration: "1" }));
  assert.throws(() => sanitizeLegacyPayload(closed), /sudah ditutup/);
});

test("security: anonymous POST cannot add, edit or delete Sheet rows", () => {
  const row = { tanggal: "2026-12-01", jam_ke: 1, guru_izin: "GURU UJI", kelas: "KELAS UJI" };
  for (const body of [row, [row], { action: "delete", id: "Log_Izin_1", ...row },
    { action: "save_inval_bundle", logs: [row], room_incidental: row }, { action: "unknown" }]) {
    const script = loadScript();
    assert.equal(script.post(body).status, "error");
    assert.deepEqual(script.writes, []);
    assert.deepEqual(script.opened, []);
  }
});

const upload = { file_name: "tugas.pdf", mime_type: "application/pdf", base64: "dGVz", schedule_date: "2026-12-23" };
const teacherUpload = { ...upload, action: "upload_leave_task_file", request_code: "IZN-1", upload_token: "t", period: 1 };
const staffUpload = { ...upload, action: "upload_task_file", auth_token: "jwt" };

test("security: teacher and staff Drive uploads still work after their Supabase check", () => {
  const teacher = loadScript();
  assert.equal(teacher.post(teacherUpload).status, "success");
  assert.deepEqual(teacher.rpcCalls, ["ejadwal_validate_public_task_upload", "ejadwal_attach_public_leave_task_file"]);
  assert.deepEqual(teacher.files, ["tugas.pdf"]);
  const staff = loadScript();
  assert.equal(staff.post(staffUpload).status, "success");
  assert.deepEqual(staff.rpcCalls, ["current_user_is_staff"]);
  assert.deepEqual(staff.files, ["tugas.pdf"]);
});

test("security: uploads refused by Supabase never reach Drive", () => {
  for (const body of [teacherUpload, staffUpload]) {
    const script = loadScript(false);
    assert.equal(script.post(body).status, "error");
    assert.deepEqual(script.files, []);
  }
});
