import { parseScheduleReadVersion, type ScheduleReadVersion } from "../../domain/schedule/versionCache";
import { createReadFlight, measureRead } from "../supabase/readPerformance";
import { getSchoolTodayISO } from "../../domain/date";
import { requireSupabaseClient } from "../supabase/client";
import type { ScheduleDataSnapshot, ScheduleReadRepository } from "./scheduleRepository";
import { mapRelationalScheduleRows, type RelationalScheduleRows } from "./supabaseScheduleMappers";
import { mapSubstituteConstraintRow, type SubstituteConstraintRow } from "./substituteConstraintMappers";
import type { SubstituteConstraint } from "../../domain/substituteAvailability";

/**
 * Guest/read-only runtime uses the same canonical schedule mapping as Admin.
 * PostgreSQL exposes only a sanitized projection through one RPC; the public RPC never opens the global teacher phone directory or leave reasons.
 * It exposes only dated contact fields on live current/future coverage slots.
 * Operational instructional tasks remain readable for any non-cancelled coverage date; private leave notes and old phone contacts remain hidden.
 * A failed request must never fall back to old data.
 */
type PublicState = { snapshot: ScheduleDataSnapshot; constraints: SubstituteConstraint[] };
const publicFlight = createReadFlight<PublicState>();
export type VersionedPublicState = PublicState & { version: ScheduleReadVersion | null };
const versionedPublicFlight = createReadFlight<VersionedPublicState | null>();

export class SupabasePublicScheduleRepository implements ScheduleReadRepository {
  private readonly getClient: typeof requireSupabaseClient;
  constructor(getClient: typeof requireSupabaseClient = requireSupabaseClient) { this.getClient = getClient; }

  loadLeaveDay(date: string, options: { force?: boolean } = {}): Promise<PublicState> {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return Promise.reject(new Error("Tanggal izin tidak valid."));
    return publicFlight(`${getSchoolTodayISO()}:leave-day:${date}`, () =>
      measureRead("public:leave-day", () => this.fetchPublicState({ start: date, end: date, leaveOnly: true })), options.force);
  }

  // Range API for future guest timetable cutover; never substitutes a scoped result for the shell.
  loadDateRange(start: string, end: string, options: { force?: boolean } = {}): Promise<PublicState> {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(start) || !/^\d{4}-\d{2}-\d{2}$/.test(end)) return Promise.reject(new Error("Rentang jadwal tidak valid."));
    return publicFlight(`${getSchoolTodayISO()}:range:${start}:${end}`, () =>
      measureRead("public:date-range", () => this.fetchPublicState({ start, end, leaveOnly: false })), options.force);
  }

  loadPublicState(options: { force?: boolean; scope?: string } = {}): Promise<PublicState> {
    // This is the sanitized public RPC only. Never share a privileged staff read.
    return publicFlight(`${getSchoolTodayISO()}:full:${options.scope ?? "shell"}`, () =>
      measureRead("public:snapshot", () => this.fetchPublicState()), options.force);
  }

  // Version and sanitized V5 snapshot are returned together. `from` leaves out older
  // dated rows; without it every date is returned.
  // A missing wrapper alone allows the caller to use the existing live V5/V4 path.
  loadVersionedPublicState(options: { force?: boolean; from?: string } = {}): Promise<VersionedPublicState | null> {
    return versionedPublicFlight(`${getSchoolTodayISO()}:versioned-shell:${options.from ?? "all"}`, () =>
      measureRead("public:versioned-snapshot", async () => {
        const { data, error } = await this.getClient().rpc("ejadwal_public_schedule_versioned_snapshot_v2", { p_from: options.from ?? null });
        if (error?.code === "PGRST202") return null;
        if (error) throw new Error(`Gagal memuat jadwal publik Supabase: ${error.message}`);
        if (!data || typeof data !== "object" || Array.isArray(data)) throw new Error("Respons jadwal publik Supabase tidak valid.");
        const envelope = data as { snapshot?: unknown; version?: unknown };
        return { ...this.mapPublicState(envelope.snapshot), version: parseScheduleReadVersion(envelope.version) };
      }), options.force);
  }

  private async fetchPublicState(scope?: { start: string; end: string; leaveOnly: boolean }): Promise<PublicState> {
    const client = this.getClient();
    const scoped = await client.rpc("ejadwal_public_schedule_scope_v5", {
      p_start: scope?.start ?? null,
      p_end: scope?.end ?? null,
      p_leave_only: scope?.leaveOnly ?? false,
    });
    // Rolling deployment: only a missing RPC permits live v4 fallback. A
    // permission, timeout or malformed response must fail closed as before.
    const { data, error } = scoped.error?.code === "PGRST202"
      ? await client.rpc("ejadwal_public_schedule_snapshot_v4")
      : scoped;
    if (error) throw new Error(`Gagal memuat jadwal publik Supabase: ${error.message}`);
    return this.mapPublicState(data);
  }

  private mapPublicState(data: unknown): PublicState {
    if (!data || typeof data !== "object" || Array.isArray(data)) {
      throw new Error("Respons jadwal publik Supabase tidak valid.");
    }
    const rows = data as unknown as RelationalScheduleRows;
    const required: (keyof RelationalScheduleRows)[] = [
      "teachers", "classes", "rooms", "scheduleMaster", "scheduleTeachers",
      "scheduleIncidentals", "incidentalTeacherOverrides", "academicEvents", "coverageSlots",
      "learningTasks", "taskResources",
    ];
    for (const key of required) {
      if (!Array.isArray(rows[key])) throw new Error(`Respons jadwal publik kehilangan ${key}.`);
    }
    const publicBlocks = (data as { normalTeachingBlocks?: unknown }).normalTeachingBlocks;
    if (!Array.isArray(publicBlocks)) {
      throw new Error("Respons jadwal publik kehilangan status tugas guru.");
    }
    return {
      snapshot: mapRelationalScheduleRows(rows),
      constraints: (publicBlocks as SubstituteConstraintRow[]).map(mapSubstituteConstraintRow),
    };
  }

  async loadSnapshot(): Promise<ScheduleDataSnapshot> {
    return (await this.loadPublicState()).snapshot;
  }
}
