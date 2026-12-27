import {DailyLeaveNotice} from "./components/DailyLeaveNotice";
import { useWideScreen } from "./hooks/useWideScreen";
import React, { useState, useEffect, useRef, lazy, Suspense } from "react";
import { canSeeWorkspaceItem, committeeLanding } from "./domain/examCommitteeAccess";
import { activeExam, initialExamMode, isExamPage, EXAM_CONTEXT_CHANGED, type PublicExamEvent } from "./domain/examSchedule";
import { readExamContext } from "./infrastructure/repositories/examScheduleRepository";
import { previewMode, previewPage, previewUrl, PREVIEW_RELOAD_WARNING, PREVIEW_MESSAGE } from "./domain/mobilePreview";
import { TeacherHeaderSearch } from "./components/ui/TeacherHeaderSearch";
import { AdminLoginModal } from "./components/ui/AdminLoginModal";
import { 
  Teacher, ScheduleItem, LogIzinItem, ActivePage, JadwalInsidentalItem, MasterRuanganItem, KalenderAkademikItem 
} from "./types";
import { Dashboard } from "./components/Dashboard";
import { LessonSkeleton } from "./components/ui/LessonSkeleton";
import { ManagementWorkspace } from "./components/WorkspaceOverview";
import { requireSupabaseClient } from "./infrastructure/supabase/client";
import { RoomEventReservationsRepository } from "./infrastructure/repositories/roomEventReservationsRepository";
import { ListMapel } from "./components/ListMapel";
import { ListGuruKelas } from "./components/ListGuruKelas";
import { JamKosongIndividu } from "./components/JamKosongIndividu";
import { JamKosongSemua } from "./components/JamKosongSemua";
import { StatistikGuruPengganti } from "./components/StatistikGuruPengganti";
import { RekapGuru } from "./components/RekapGuru";
import { TabelJamKosong } from "./components/TabelJamKosong";
import { 
  ShieldAlert, ShieldCheck, Database, LogOut, 
  HelpCircle, Wifi, WifiOff, RefreshCw, Layers,
  Menu, X, Home, Calendar, BookOpen, Clock, Users, UserPlus, 
  History, BarChart2, BarChart3, Upload, ClipboardList, Table, GraduationCap, Building2,
  ChevronLeft, ChevronRight, PanelLeft, PanelLeftClose, PanelLeftOpen, ClipboardCheck, FileUp, Ban, CalendarDays, CalendarPlus2, GitBranch, BellRing, CalendarRange, Smartphone, Monitor
} from "lucide-react";
import { AdminAccount } from "./types";
import { isSupabaseConfigured } from "./infrastructure/supabase/client";
import { getCurrentUserContext, signInWithPassword, signOut } from "./infrastructure/auth/supabaseAuthRepository";
import { reusableVersionedMaster, snapshotVersionChanged, canAutoRefreshVersion, VERSION_POLL_MS, type VersionedMasterStamp, type SnapshotVersionStamp } from "./domain/schedule/versionCache";
import { SupabaseScheduleVersionRepository } from "./infrastructure/repositories/supabaseScheduleVersionRepository";
import { SupabaseScheduleRepository, type StableScheduleRows } from "./infrastructure/repositories/supabaseScheduleRepository";
import { SupabasePublicScheduleRepository } from "./infrastructure/repositories/supabasePublicScheduleRepository";
import { olderHistoryStart, recentHistoryStart } from "./domain/schedule/publicHistory";
import { SupabaseSubstituteConstraintRepository } from "./infrastructure/repositories/supabaseSubstituteConstraintRepository";
import { SupabaseInvalWriteRepository } from "./infrastructure/repositories/supabaseInvalWriteRepository";
import { buildInvalWriteBundle, type InvalWriteMetadata } from "./domain/inval/invalWrite";
import { getSchoolTodayISO, isTaskRecoveryDateActive } from "./domain/date";
import type { SubstituteConstraint } from "./domain/substituteAvailability";

import { T, useLanguage } from './i18n/LanguageProvider';
import { LanguageSelector } from './i18n/LanguageSelector';
import { preloadablePage } from './components/ui/preloadablePage';
// Keep the daily Dashboard eager; feature modules load only on navigation.
const JadwalLengkap = preloadablePage(() => import("./components/JadwalLengkap").then(m => m.JadwalLengkap));
const JadwalKelas = preloadablePage(() => import("./components/JadwalKelas").then(m => m.JadwalKelas));
const JadwalRuangan = lazy(() => import("./components/JadwalRuangan").then(m => ({ default: m.JadwalRuangan })));
const InputGuruPengganti = lazy(() => import("./components/InputGuruPengganti").then(m => ({ default: m.InputGuruPengganti })));
const LogGuruPengganti = lazy(() => import("./components/LogGuruPengganti").then(m => ({ default: m.LogGuruPengganti })));
const LeaveRequestForm = lazy(() => import("./components/LeaveRequestForm").then(m => ({ default: m.LeaveRequestForm })));
const MedicalRecords = lazy(() => import("./components/MedicalRecords").then(m=>({default:m.MedicalRecords})));
const LeaveApprovalAdmin = lazy(() => import("./components/LeaveApprovalAdmin").then(m => ({ default: m.LeaveApprovalAdmin })));
const ApprovedLeaveMaintenanceAdmin = lazy(() => import("./components/ApprovedLeaveMaintenanceAdmin").then(m => ({ default: m.ApprovedLeaveMaintenanceAdmin })));
const LateTaskCompletion = lazy(() => import("./components/LateTaskCompletion").then(m => ({ default: m.LateTaskCompletion })));
const AdminMasterData = lazy(() => import("./components/AdminMasterData").then(m => ({ default: m.AdminMasterData })));
const TemporaryClassAdmin = lazy(() => import("./components/TemporaryClassAdmin").then(m => ({ default: m.TemporaryClassAdmin })));
const DatedScheduleImporter = lazy(() => import("./components/DatedScheduleImporter").then(m => ({ default: m.DatedScheduleImporter })));
const ScheduleMassImporter = lazy(() => import("./components/ScheduleMassImporter").then(m => ({ default: m.ScheduleMassImporter })));
const SyaikhScheduleMassImporter = lazy(() => import("./components/SyaikhScheduleMassImporter").then(m => ({ default: m.SyaikhScheduleMassImporter })));
const ScheduleQuickEditor = lazy(() => import("./components/ScheduleQuickEditor").then(m => ({ default: m.ScheduleQuickEditor })));
const SubstituteConstraintAdmin = lazy(() => import("./components/SubstituteConstraintAdmin").then(m => ({ default: m.SubstituteConstraintAdmin })));
const AcademicCalendarAdmin = lazy(() => import("./components/AcademicCalendarAdmin").then(m => ({ default: m.AcademicCalendarAdmin })));
const OperationalCalendarV319Admin = lazy(() => import("./components/OperationalCalendarV319Admin").then(m => ({ default: m.OperationalCalendarV319Admin })));
const EducationCalendar = lazy(() => import("./components/EducationCalendar").then(m => ({ default: m.EducationCalendar })));
const EducationCalendarAdmin = lazy(() => import("./components/EducationCalendarAdmin").then(m => ({ default: m.EducationCalendarAdmin })));
const IncidentalScheduleAdmin = lazy(() => import("./components/IncidentalScheduleAdmin").then(m => ({ default: m.IncidentalScheduleAdmin })));
const ScheduleControlCenter = lazy(() => import("./components/ScheduleControlCenter").then(m => ({ default: m.ScheduleControlCenter })));
const OperationalActionCenter = lazy(() => import("./components/OperationalActionCenter").then(m => ({ default: m.OperationalActionCenter })));
const ManagementAnalytics = lazy(() => import("./components/ManagementAnalytics").then(m => ({ default: m.ManagementAnalytics })));
const ExamControllingWorkspace = lazy(() => import("./components/ExamControllingWorkspace").then(m => ({ default: m.ExamControllingWorkspace })));
const ExamCommitteeWorkspace = lazy(() => import("./components/ExamCommitteeWorkspace").then(m => ({ default: m.ExamCommitteeWorkspace })));
const ExamAnalyticsWorkspace = lazy(() => import("./components/ExamAnalyticsWorkspace").then(m => ({ default: m.ExamAnalyticsWorkspace })));
const ExamLogWorkspace = lazy(() => import("./components/ExamLogWorkspace").then(m => ({ default: m.ExamLogWorkspace })));
const ExamBadalWorkspace = lazy(() => import("./components/ExamBadalWorkspace").then(m => ({ default: m.ExamBadalWorkspace })));
const ExamSupervisorBroadcastWorkspace = lazy(() => import("./components/ExamSupervisorBroadcastWorkspace").then(m => ({ default: m.ExamSupervisorBroadcastWorkspace })));
const ExamScheduleWorkspace = lazy(() => import("./components/ExamScheduleWorkspace").then(m => ({ default: m.ExamScheduleWorkspace })));
const ExamLeaveWorkspace = lazy(() => import("./components/ExamLeaveWorkspace").then(m => ({ default: m.ExamLeaveWorkspace })));
const ExamFoundationAdmin = lazy(() => import("./components/ExamFoundationAdmin").then(m => ({ default: m.ExamFoundationAdmin })));
const TeacherIndividualStatistics = lazy(() => import("./components/TeacherIndividualStatistics").then(m => ({ default: m.TeacherIndividualStatistics })));

const DEFAULT_API_URL = "https://script.google.com/macros/s/AKfycbweCcMn4d389P4vyTFf6qM17pxNWfjzqYnTcMEkAtjak8NFXzM0tqt7Nb5xDdx5hbn2jw/exec";

const OLD_DEFAULT_API_URLS = [
  "https://script.google.com/macros/s/AKfycbyvr4Giwx_xWK8FxXAF38dO2ilNSTeS0A7BupO_bF4S7otg66Z_W1Kr6zL0J3Q7Ln3XZg/exec",
  "https://script.google.com/macros/s/AKfycbwJTUGhRvtfXTitbQcs0S6ACB3l_6VQt8BYxbJuOUh8zQiSKXYsIR0zFHmcoZt-8_Jj/exec",
  "https://script.google.com/macros/s/AKfycbyhxTnbSgDi8btZ4L4PKuUxaFvbQUzF-iqmaCgGTM_rCdXGHZubYe-S5qUf92tTkOhKlg/exec",
  "https://script.google.com/macros/s/AKfycbx-Gb7Nd2i0nprHxZ5I7D5qrmfVmnAikdhsFXhoAa-voWIsD2d7l-Cnn8iHjPCyeFi3oQ/exec",
  "https://script.google.com/macros/s/AKfycbyFzDIDUnJV5x3qCtOu5B7iW5ZsLTB7Dv4RWB-2mh3LqEhCN9ePlEG6TiVMUSck1blZag/exec",
  "https://script.google.com/macros/s/AKfycbykdgn4RIJ278Vi72882tBzscRStDgq3djQV1fMhuuoZlKyogbxjZaqwHY3sBW_bDaIgw/exec",
  "https://script.google.com/macros/s/AKfycbypksJLLcqS_unneCbLB06gcWYfW9QMrJHBnsn9LeE3KfyAzLsJ-k1sU3zTvUs1uMV2rQ/exec",
  "https://script.google.com/macros/s/AKfycbz7L-wryLIq0XAg9CPsFT3FvuRpegD8YjFut_Z6edLctqHfNP1xiRDM38P1PLSkecME/exec",
  "https://script.google.com/macros/s/AKfycbyqmK6N1Fzkm5irhbYKrA3knrOKllh8Acd4aYDkRD96pn6uGYCW7pFRjxNs-pvM13phSA/exec",
  "https://script.google.com/macros/s/AKfycbxr3Q2tdS8izTiXX4DNjaKapcRBNCPzdH9ETro9PeK_kt1pdkiL773lzm65zpopqMkXNQ/exec",
  "https://script.google.com/macros/s/AKfycbyimCptRKiJRqP5HjdTLCbWjNHPdr6mJ3iotPsY94-H_S5rl67AZeD0TqzSb8ZaGviQ7g/exec"
];

export default function App() {
  const { language, t } = useLanguage();
  // --- STATE ---
  const [teachers, setTeachers] = useState<Teacher[]>([]);
  const [schedules, setSchedules] = useState<ScheduleItem[]>([]);
  const [logs, setLogs] = useState<LogIzinItem[]>([]);
  const [temporaryClasses, setTemporaryClasses] = useState<import("./domain/schedule/temporaryClasses").TemporaryClass[]>([]);
  const [jadwalInsidental, setJadwalInsidental] = useState<JadwalInsidentalItem[]>([]);

  const [masterRuangan, setMasterRuangan] = useState<MasterRuanganItem[]>([]);

  const [kalenderAkademik, setKalenderAkademik] = useState<KalenderAkademikItem[]>([]);

  const [selectedTeacher, setSelectedTeacherState] = useState<string>(()=>localStorage.getItem("selectedTeacher") || "");
  const [isAdmin, setIsAdmin] = useState<boolean>(() => {
    const storedAdmin = localStorage.getItem("db_is_admin");
    return storedAdmin === "true";
  });

  const [isExamCommittee, setIsExamCommittee] = useState(false);
  const staffSignedIn = isAdmin || isExamCommittee;
  // Keep admin status synced to localStorage
  useEffect(() => {
    localStorage.setItem("db_is_admin", isAdmin ? "true" : "false");
  }, [isAdmin]);
  const [activePage, setActivePageRaw] = useState<ActivePage>(() => previewPage(window.location.search));
  const weeklyDraftDirty = useRef(false);
  const setWeeklyDraftDirty = React.useCallback((dirty:boolean)=>{weeklyDraftDirty.current=dirty},[]);
  const setActivePage = React.useCallback((page:ActivePage)=>{if(weeklyDraftDirty.current){if(page==="tabel-jam-kosong")return;if(!window.confirm("Ada draf Multi Edit belum disimpan. Tinggalkan halaman?"))return;}weeklyDraftDirty.current=false;setActivePageRaw(page)},[]);
  const [examMode, setExamMode] = useState(() => isExamPage(previewPage(window.location.search)) || previewPage(window.location.search) === "exam-leave");
  const [examEvents, setExamEvents] = useState<PublicExamEvent[]>([]);
  const [contextReady, setContextReady] = useState(false);
  const [contextError, setContextError] = useState("");
  const [examRefresh, setExamRefresh] = useState(0);
  const [authReady, setAuthReady] = useState(false);
  const contextInitialized = useRef(false);
  const manualContext = useRef<{date:string;mode:string}|null>(null);
  const contextRequest = useRef(0);
  const lastContextRead = useRef(0);
  const pageRef = useRef(activePage); pageRef.current = activePage;
  const examAdminPage = activePage === "exam-supervisor-broadcast" || activePage === "exam-controlling" || activePage === "exam-committee" || activePage === "exam-analytics" || activePage === "exam-log" || activePage === "exam-badal" || activePage === "exam-availability" || activePage === "exam-periods" || activePage === "exam-import" || activePage === "exam-leave-approval";
  const needsRegular = activePage !== "medical-records" && !examMode && !examAdminPage && activePage !== "exam-leave";
  const switchContext = (next: boolean) => {
    if (examMode === next && !examAdminPage) return;
    if (weeklyDraftDirty.current && !window.confirm("Buang draf Multi Edit?")) return;
    weeklyDraftDirty.current=false;
    if (!window.confirm(t("Beralih mode? Pastikan perubahan sudah disimpan."))) return;
    manualContext.current = {date:getSchoolTodayISO(),mode:next?"exam":"regular"};
    if (!next) setSnapshotLoading(true);
    setExamMode(next); pageRef.current=next?"exam-dashboard":"dashboard";setActivePage(pageRef.current);
    setIsMobileMenuOpen(false); setScheduleEditorState(null);
  };
  const inMobilePreview = previewMode(window.location.search, window.parent !== window) === "frame";
  useEffect(() => {
    if (inMobilePreview) window.parent.postMessage({ type: PREVIEW_MESSAGE, action: "page", page: activePage }, window.location.origin);
  }, [activePage, inMobilePreview]);
  const switchViewport = () => {
    if (inMobilePreview) {
      window.parent.postMessage({ type: PREVIEW_MESSAGE, action: "exit", page: activePage }, window.location.origin);
      return;
    }
    if (!window.confirm(t(PREVIEW_RELOAD_WARNING))) return;
    window.location.replace(previewUrl(window.location.href, "mobile", activePage));
  };
  const [staffWorkspace, setStaffWorkspace] = useState<"management" | "teacher">("management");
  // On computers the teacher Dashboard shows today's leave as an icon with a pop-up.
  const wideScreen = useWideScreen();
  const [leaveCount, setLeaveCount] = useState<number | null>(0);
  const [leaveSlot, setLeaveSlot] = useState<HTMLElement | null>(null);
  useEffect(() => { setStaffWorkspace("management"); }, [isAdmin]);
  const [scheduleEditorState, setScheduleEditorState] = useState<{ items: ScheduleItem[]; initialDate?: string; datedOnly?: boolean } | null>(null);
  const [schoolToday, setSchoolToday] = useState<string>(() => getSchoolTodayISO());
  useEffect(() => {
    if (isExamCommittee || !contextReady || contextError || (activePage !== "dashboard" && activePage !== "exam-dashboard")) return;
    const manual = manualContext.current?.date===schoolToday?manualContext.current.mode:null;
    const next = manual === "exam" || (manual !== "regular" && Boolean(activeExam(examEvents,schoolToday)));
    if (examMode!==next) setExamMode(next);
    const target=next?"exam-dashboard":"dashboard";
    if (activePage!==target) setActivePage(target);
  },[activePage,contextReady,contextError,examEvents,schoolToday,examMode,isExamCommittee]);
  const [calendarAuthEpoch, setCalendarAuthEpoch] = useState(0);
  const [substituteConstraints, setSubstituteConstraints] = useState<SubstituteConstraint[]>([]);

  // Keep actionable task-recovery queues aligned with the Jakarta school date,
  // including when E-Jadwal stays open across midnight.
  useEffect(() => {
    const timer = window.setInterval(() => {
      const next = getSchoolTodayISO();
      setSchoolToday((current) => current === next ? current : next);
    }, 60_000);
    return () => window.clearInterval(timer);
  }, []);

  const reloadExamContext = async () => {
    const request = ++contextRequest.current;
    lastContextRead.current = Date.now();
    try {
      const events = await readExamContext();
      if (request !== contextRequest.current) return;
      setExamEvents(events); setContextError("");
      const today = getSchoolTodayISO();
      const page = pageRef.current;
      if (!contextInitialized.current) {
        if (isExamPage(page) || page === "exam-leave") manualContext.current={date:today,mode:"exam"};
        const next = manualContext.current?.date===today ? manualContext.current.mode==="exam" : page.startsWith("exam-") || initialExamMode(page, null, events, today);
        setExamMode(next); if (next && page === "dashboard") setActivePage("exam-dashboard");
      } else if (page === "dashboard" || page === "exam-dashboard") {
        const manual=manualContext.current?.date===today?manualContext.current.mode:null;
        const next = manual === "exam" || (manual !== "regular" && Boolean(activeExam(events,today)));
        setExamMode(next); setActivePage(next ? "exam-dashboard" : "dashboard");
      }
      contextInitialized.current = true;
    } catch (error) {
      if (request !== contextRequest.current) return;
      setContextError(error instanceof Error ? error.message : String(error));
      // Regular mode remains usable if context metadata fails; do not infer an empty exam schedule.
    } finally { if(request === contextRequest.current) setContextReady(true); }
  };
  useEffect(() => {
    void reloadExamContext();
    const published = () => { void reloadExamContext(); setExamRefresh(v=>v+1); };
    const visible = () => { if(document.visibilityState === "visible" && Date.now()-lastContextRead.current>=60_000) { void reloadExamContext(); if(isExamPage(pageRef.current)||pageRef.current==="exam-supervisor-broadcast") setExamRefresh(v=>v+1); } };
    window.addEventListener(EXAM_CONTEXT_CHANGED,published);
    document.addEventListener("visibilitychange",visible);
    return () => { ++contextRequest.current; window.removeEventListener(EXAM_CONTEXT_CHANGED,published); document.removeEventListener("visibilitychange",visible); };
  },[schoolToday]);

  // Admin Account & Login States
  const [adminUser, setAdminUser] = useState<AdminAccount | null>(() => {
    const stored = localStorage.getItem("db_admin_user");
    return stored ? JSON.parse(stored) : null;
  });
  const [showLoginModal, setShowLoginModal] = useState<boolean>(false);

  // Sidebar & Global Header Search States
  const [isSidebarCollapsed, setIsSidebarCollapsed] = useState<boolean>(false);
  const [isMobileMenuOpen, setIsMobileMenuOpen] = useState(false);
  useEffect(() => {
    if (!isMobileMenuOpen) return;
    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key === "Escape") setIsMobileMenuOpen(false);
    };
    window.addEventListener("keydown", closeOnEscape);
    return () => window.removeEventListener("keydown", closeOnEscape);
  }, [isMobileMenuOpen]);
  const snapshotRequestRef = useRef(0);
  const staffMasterRef = useRef<VersionedMasterStamp<StableScheduleRows> | null>(null);
  const snapshotVersionRef = useRef<SnapshotVersionStamp | null>(null);
  const versionPollInFlight = useRef(false);
  const lastVersionCheckAt = useRef(0);
  const [versionNotice, setVersionNotice] = useState(false);
  const [snapshotLoading, setSnapshotLoading] = useState(true);
  const [snapshotLoaded, setSnapshotLoaded] = useState(false);
  const [snapshotError, setSnapshotError] = useState("");
  // Visitors open with recent and upcoming dates; older dates load when a page shows them.
  const [loadedFrom, setLoadedFrom] = useState<string | null>(null); // null: every date is loaded
  const [historyFrom, setHistoryFrom] = useState<string | null>(null); // oldest date asked for so far
  const historyFromRef = useRef(historyFrom); historyFromRef.current = historyFrom;
  const historyLoading = historyFrom !== null && loadedFrom !== null && historyFrom < loadedFrom;
  const showScheduleDate = React.useCallback((date: string) => {
    const start = olderHistoryStart(date, loadedFrom);
    if (start) setHistoryFrom(start);
  }, [loadedFrom]);
  // Also runs when a load ends: an even older date may have been asked for in the meantime.
  useEffect(() => { if (historyLoading) void refreshPublicSupabase(false, true); }, [historyLoading, loadedFrom]);

  // Legacy Apps Script URL retained ONLY for optional Google Drive task bridge
  const [apiUrl] = useState<string>(() => {
    const val = localStorage.getItem("db_api_url");
    if (val === null || OLD_DEFAULT_API_URLS.includes(val)) {
      localStorage.setItem("db_api_url", DEFAULT_API_URL);
      return DEFAULT_API_URL;
    }
    return val;
  });

  // Custom Confirmation Dialog State
  const [confirmDialog, setConfirmDialog] = useState<{
    isOpen: boolean;
    title: string;
    message: string;
    onConfirm: () => void;
  }>({
    isOpen: false,
    title: "",
    message: "",
    onConfirm: () => {}
  });

  const triggerConfirm = (title: string, message: string, onConfirmCallback: () => void) => {
    setConfirmDialog({
      isOpen: true,
      title,
      message,
      onConfirm: () => {
        onConfirmCallback();
        setConfirmDialog(prev => ({ ...prev, isOpen: false }));
      }
    });
  };

  const applySupabaseSnapshot = (snapshot: Awaited<ReturnType<SupabaseScheduleRepository["loadSnapshot"]>>, from: string | null = null) => {
    setSnapshotLoaded(true);
    setLoadedFrom(from);
    setTeachers(snapshot.teachers);
    setSchedules(snapshot.schedules);
    setLogs(snapshot.logs);
    setJadwalInsidental(snapshot.jadwalInsidental);
    setTemporaryClasses(snapshot.temporaryClasses || []);
    setMasterRuangan(snapshot.masterRuangan);
    setKalenderAkademik(snapshot.kalenderAkademik);
  };

  const clearRuntimeSnapshot = () => {
    staffMasterRef.current = null;
    snapshotVersionRef.current = null;
    setVersionNotice(false);
    setSnapshotLoaded(false);
    setLoadedFrom(null);
    setHistoryFrom(null);
    setTeachers([]);
    setSchedules([]);
    setLogs([]);
    setJadwalInsidental([]);
    setTemporaryClasses([]);
    setMasterRuangan([]);
    setKalenderAkademik([]);
  };

  const refreshPublicSupabase = async (force = false, background = false) => {
    staffMasterRef.current = null;
    const requestId = ++snapshotRequestRef.current;
    snapshotVersionRef.current = null;
    if (!background) { setVersionNotice(false); setSnapshotLoading(true); }
    setSnapshotError("");
    try {
      const publicRepo = new SupabasePublicScheduleRepository();
      const from = historyFromRef.current ?? recentHistoryStart(getSchoolTodayISO());
      const versioned = await publicRepo.loadVersionedPublicState({ force, from });
      if (requestId !== snapshotRequestRef.current) return;
      const { snapshot, constraints } = versioned ?? await publicRepo.loadPublicState({ force });
      const version = versioned?.version ?? null;
      if (requestId !== snapshotRequestRef.current) return;
      snapshotVersionRef.current = version ? { scope: "public", version } : null;
      lastVersionCheckAt.current = Date.now();
      setVersionNotice(false);
      applySupabaseSnapshot(snapshot, versioned ? from : null);
      setSubstituteConstraints(constraints);
    } catch (error) {
      if (requestId !== snapshotRequestRef.current) return;
      clearRuntimeSnapshot(); // Fail closed: never resurrect old GAS/localStorage schedule.
      setSnapshotError(error instanceof Error ? error.message : "Gagal membaca jadwal Supabase.");
    } finally {
      if (requestId === snapshotRequestRef.current) setSnapshotLoading(false);
    }
  };

  const refreshFromSupabase = async (mode: "full" | "operational" = "full") => {
    const previous: VersionedMasterStamp<StableScheduleRows> | null = staffMasterRef.current;
    if (mode === "full") staffMasterRef.current = null;
    const requestId = ++snapshotRequestRef.current;
    snapshotVersionRef.current = null;
    setVersionNotice(false);
    setSnapshotLoading(true);
    setSnapshotError("");
    try {
      if (!isSupabaseConfigured) throw new Error("Supabase belum dikonfigurasi di .env.local.");
      const [context, version] = await Promise.all([getCurrentUserContext(), new SupabaseScheduleVersionRepository().read()]);
      if (!context || !context.roles.some((role) => role === "ADMIN" || role === "WAKASEK")) {
        throw new Error("Session ADMIN/WAKASEK Supabase diperlukan.");
      }
      const today = getSchoolTodayISO();
      const owner = `${context.user.id}:${[...context.roles].sort().join(",")}:${today}`;
      const readStartedAt = Date.now();
      // No server token (old DB, error, malformed response) => full live read.
      const reuse = mode === "operational" ? reusableVersionedMaster<StableScheduleRows>(previous, owner, readStartedAt, version, today) : undefined;
      const repository = new SupabaseScheduleRepository();
      const [state, constraints] = await Promise.all([
        // On a selective-read error retry a full read, not stale cached data.
        repository.loadState(reuse).catch(error => { if (!reuse) throw error; return repository.loadState(); }),
        new SupabaseSubstituteConstraintRepository().listActiveConstraints(),
      ]);
      const { snapshot, stableRows } = state;
      if (requestId !== snapshotRequestRef.current) return { context, snapshot, constraints };
      staffMasterRef.current = {
        owner, rows: stableRows, version,
        loadedAt: reuse && stableRows.teachers === reuse.teachers ? previous!.loadedAt : readStartedAt,
      };
      snapshotVersionRef.current = version ? { scope: "staff", version } : null;
      lastVersionCheckAt.current = Date.now();
      applySupabaseSnapshot(snapshot);
      setSubstituteConstraints(constraints);
      return { context, snapshot, constraints };
    } catch (error) {
      if (requestId === snapshotRequestRef.current) {
        clearRuntimeSnapshot();
        setSnapshotError(error instanceof Error ? error.message : "Gagal membaca jadwal Supabase.");
      }
      throw error;
    } finally {
      if (requestId === snapshotRequestRef.current) setSnapshotLoading(false);
    }
  };

  const handleAdminLogout = async () => {
    ++snapshotRequestRef.current;
    staffMasterRef.current = null;
    snapshotVersionRef.current = null;
    setVersionNotice(false);
    setSnapshotLoading(true);
    try { await signOut(); } catch { /* local shell still exits even if network signout fails */ }
    ++snapshotRequestRef.current;
    clearRuntimeSnapshot();
    setIsAdmin(false);
    setIsExamCommittee(false);
    if (isExamCommittee || activePage === "exam-supervisor-broadcast") setActivePage(examMode ? "exam-dashboard" : "dashboard");
    setAdminUser(null);
    setScheduleEditorState(null);
    setCalendarAuthEpoch(v => v + 1); // purge privileged calendar component state after sign-out
    setSubstituteConstraints([]); // Do not retain staff-only restriction data after logout.
    localStorage.removeItem("db_admin_user");
  };

  // --- SUPABASE-ONLY BOOT ---
  // No runtime read from Google Sheets, fixtures, or cached schedule data.
  // Admin ON/OFF only changes permissions; both modes use live Supabase.
  useEffect(() => {
    // Purge legacy browser snapshots to avoid exposing outdated or privileged
    // data after a login/logout transition. Only live Supabase state is used.
    for (const key of ["db_teachers", "db_schedules", "db_logs", "db_jadwal_insidental", "db_master_ruangan", "db_kalender_akademik"]) {
      localStorage.removeItem(key);
    }
    setSelectedTeacherState(localStorage.getItem("selectedTeacher") || "");
    const adminRouteRequested = window.location.pathname.includes("/admin")
      || window.location.hash.includes("admin")
      || window.location.search.includes("admin=true")
      || window.location.search.includes("role=admin");
    let cancelled = false;
    void getCurrentUserContext()
      .then(async (context) => {
        if (cancelled) return;
        const staff = Boolean(context?.roles.some((role) => role === "ADMIN" || role === "WAKASEK"));
        const committee = Boolean(!staff && context?.roles.includes("EXAM_COMMITTEE"));
        setIsExamCommittee(committee);
        if (committee) {
          const landing = committeeLanding(previewPage(window.location.search), new URLSearchParams(window.location.search).has("neo-page"));
          setIsAdmin(false); setExamMode(landing.examMode);
          manualContext.current={date:getSchoolTodayISO(),mode:landing.examMode?"exam":"regular"};
          pageRef.current=landing.page;setActivePage(landing.page);
          setAdminUser({id:context!.user.email||context!.user.id,password:"",nama:context!.displayName});
        } else if (staff && localStorage.getItem("db_is_admin") === "true") {
          setIsAdmin(true);
          setAdminUser({ id: context!.user.email || context!.user.id, password: "", nama: context!.displayName });
        } else {
          setIsAdmin(false);
          // Public RPC provides only operational no-teaching flags, without
          // leaking private substitute restriction reasons/notes.
          if (adminRouteRequested) setShowLoginModal(true);
        }
      })
      .catch(() => {
        if (cancelled) return;
        setIsAdmin(false);
        if (adminRouteRequested) setShowLoginModal(true);
      }).finally(() => { if (!cancelled) setAuthReady(true); });
    return () => { cancelled = true; };
  }, []);

  useEffect(() => {
    if (!contextReady || !authReady) return;
    if (!needsRegular) { ++snapshotRequestRef.current; clearRuntimeSnapshot(); setSubstituteConstraints([]); setSnapshotLoading(false); setSnapshotError(""); return; }
    if (isAdmin) { void refreshFromSupabase().catch(() => {}); }
    else {
      // Automatically refresh guest contacts when Jakarta changes date.
      // Previous-day phone numbers expire even in a browser left open overnight.
      setLogs((existing) => existing.map((log) => log.tanggal < schoolToday
        ? { ...log, whatsapp_guru_izin: null, whatsapp_guru_pengganti: null }
        : log));
      void refreshPublicSupabase();
    }
  }, [isAdmin, schoolToday, contextReady, authReady, needsRegular]);

  // HF11.3: only a tiny version check in a visible, idle tab. Staff and
  // interactive pages get a notice instead of an automatic form remount.
  useEffect(() => {
    if (!needsRegular || !authReady || !contextReady || snapshotLoading || snapshotError || showLoginModal || scheduleEditorState || confirmDialog.isOpen) return;
    let cancelled = false;
    const scope = isAdmin ? "staff" : "public";
    const check = async () => {
      if (cancelled || document.visibilityState !== "visible" || versionPollInFlight.current || !snapshotVersionRef.current) return;
      versionPollInFlight.current = true;
      lastVersionCheckAt.current = Date.now();
      const requestId = snapshotRequestRef.current;
      try {
        const next = await new SupabaseScheduleVersionRepository().read();
        if (cancelled || requestId !== snapshotRequestRef.current || document.visibilityState !== "visible") return;
        if (!next || !snapshotVersionChanged(snapshotVersionRef.current, scope, next)) return;
        setVersionNotice(true);
        if (canAutoRefreshVersion(scope, activePage)) await refreshPublicSupabase(true, true);
      } finally { versionPollInFlight.current = false; }
    };
    // Navigation can reset the interval; do not starve checks in an active tab.
    if (Date.now() - lastVersionCheckAt.current >= VERSION_POLL_MS) void check();
    const timer = window.setInterval(() => { void check(); }, VERSION_POLL_MS);
    const onVisible = () => { if (document.visibilityState === "visible") void check(); };
    document.addEventListener("visibilitychange", onVisible);
    return () => { cancelled = true; window.clearInterval(timer); document.removeEventListener("visibilitychange", onVisible); };
  }, [isAdmin, activePage, schoolToday, snapshotLoading, snapshotError, showLoginModal, scheduleEditorState, confirmDialog.isOpen, needsRegular, authReady, contextReady]);

  // Requirement 1: Save selected teacher to localStorage so all page filters match
  const setSelectedTeacher = (name: string) => {
    setSelectedTeacherState(name);
    localStorage.setItem("selectedTeacher", name);
  };

  // Admin operational writes are Supabase-only in V3.12.4.
  const handleAddLogs = async (
    newLogsData: Omit<LogIzinItem, "id">[],
    roomIncidentalData?: {
      tanggal: string; kelas: string; jam_ke: number; mapel: string; ruangan: string; alasan: string; tipe_insidental: string;
    },
    metadata?: InvalWriteMetadata,
  ) => {
    const context = await getCurrentUserContext();
    if (!context || !context.roles.some((role) => role === "ADMIN" || role === "WAKASEK")) {
      throw new Error("Login Supabase ADMIN/WAKASEK diperlukan untuk menyimpan badal.");
    }
    const constraints = await new SupabaseSubstituteConstraintRepository().listActiveConstraints();
    const bundle = buildInvalWriteBundle({
      logs: newLogsData,
      roomIncidental: roomIncidentalData,
      metadata,
      teachers,
      constraints,
    });
    await new SupabaseInvalWriteRepository().saveBundle(bundle);
    await refreshFromSupabase("operational");
  };

  // Delete operational coverage from Supabase; audit history is preserved.
  const handleDeleteLog = (id: string) => {
    triggerConfirm(
      "Hapus Catatan Log",
      "Batalkan catatan ini dari daftar operasional? Data asli (termasuk impor lama) dan jejak audit tetap tersimpan di Supabase. Tindakan ini tidak dapat dibatalkan dari layar ini.",
      async () => {
        try {
          await new SupabaseInvalWriteRepository().deleteAssignment({
            coverageSlotId: id,
            deleteNote: "Pembatalan administratif via Log Izin & WA (RC3.4.6)",
          });
          await refreshFromSupabase("operational");
        } catch (err) {
          alert(err instanceof Error ? err.message : String(err));
        }
      },
    );
  };

  // Replace an existing substitute without touching the leave or attached task.
  const handleReplaceLogSubstitute = async (
    log: LogIzinItem,
    substituteTeacherId: string,
    constraintIds: string[] = [],
    overrideNote?: string,
  ) => {
    if (!isAdmin) throw new Error("Admin Mode diperlukan untuk mengubah log badal.");
    const auth = await getCurrentUserContext();
    if (!auth?.roles.some((role) => role === "ADMIN" || role === "WAKASEK")) {
      throw new Error("Login Supabase ADMIN/WAKASEK diperlukan untuk mengganti guru badal.");
    }
    await new SupabaseInvalWriteRepository().replaceSubstitute({
      coverageSlotId: log.id,
      substituteTeacherId,
      constraintIds,
      overrideNote,
    });
    await refreshFromSupabase("operational");
  };

  const handleCorrectManualReason = async (log: LogIzinItem, newReason: string, note: string) => {
    const ctx = await getCurrentUserContext();
    if (!ctx?.roles.some(role=>role==='ADMIN'||role==='WAKASEK'))
      throw new Error('Login Supabase ADMIN/WAKASEK diperlukan.');
    const { error } = await requireSupabaseClient().rpc('ejadwal_correct_manual_inval_reason_rc17', {
      p_coverage_slot_id: log.id, p_reason: newReason, p_note: note,
    });
    if (error) throw new Error(`Koreksi alasan gagal: ${error.message}`);
    await refreshFromSupabase("operational");
  };

  const currentTeacherObj = teachers.find(t => t.nama === selectedTeacher);

  const missingTeacherTaskCount = new Set(logs.filter((log) =>
    selectedTeacher
    && log.guru_izin?.trim().toLocaleLowerCase("id-ID") === selectedTeacher.trim().toLocaleLowerCase("id-ID")
    && Boolean(String(log.guru_pengganti || "").trim())
    && !String(log.tugas || "").trim()
    && isTaskRecoveryDateActive(log.tanggal, schoolToday)
  ).map((log) => [log.tanggal, Number(log.jam_ke), String(log.mapel || "").trim().toLocaleLowerCase("id-ID"), String(log.guru_pengganti || "").trim().toLocaleLowerCase("id-ID")].join("|"))).size;

  // Category metadata is shared by desktop, collapsed, and mobile navigation.
  // Keep page IDs intact: renaming/reordering must never change existing routes.
  const navItems = [
    { id: "dashboard", label: "Dashboard", icon: Home, adminOnly: false },

    // Guru / umum: first-use navigation is grouped around daily workflows.
    { id: "jadwal-lengkap", label: "Jadwal Pribadi", icon: Calendar, adminOnly: false, section: "Jadwal" },
    { id: "jadwal-kelas", label: "Jadwal Kelas", icon: Layers, adminOnly: false },
    { id: "jadwal-ruangan", label: "Jadwal Ruangan", icon: Building2, adminOnly: false },
    { id: "education-calendar", label: "Kalender Pendidikan", icon: CalendarDays, adminOnly: false },

    { id: "ajukan-izin", label: "Ajukan Izin", icon: ClipboardCheck, adminOnly: false, section: "Perizinan" },
    { id: "lengkapi-tugas", label: missingTeacherTaskCount > 0 ? `${t("Lengkapi Tugas")} (${missingTeacherTaskCount})` : t("Lengkapi Tugas"), icon: FileUp, adminOnly: false },

    { id: "guru-pengampu-kelas", label: "Guru per Kelas", icon: GraduationCap, adminOnly: false, section: "Statistik" },
    { id: "list-mapel", label: "List Mapel Diajar", icon: BookOpen, adminOnly: false },
    { id: "jam-kosong-individu", label: "Jam Kosong Indiv", icon: Clock, adminOnly: false },

    // Admin menu: by task rather than by the historical insertion order.
    { id: "approval-izin", label: "Persetujuan Izin", icon: ShieldCheck, adminOnly: true, section: "Administrasi" },
    { id: "approved-leave-list", label: "Edit Izin", icon: ClipboardCheck, adminOnly: true },
    { id: "action-center", label: "Action Center", icon: BellRing, adminOnly: true },
    { id: "input-pengganti", label: "Input Badal", icon: UserPlus, adminOnly: true },
    { id: "log-pengganti", label: "Log Izin & WA", icon: History, adminOnly: true },

    { id: "schedule-incidental", label: "Jadwal Insidental", icon: CalendarPlus2, adminOnly: true, section: "Kelola Jadwal & Kalender" },
    { id: "substitute-constraints", label: "Aturan Guru Badal", icon: Ban, adminOnly: true },
    { id: "academic-calendar", label: "Kalender Akademik", icon: CalendarDays, adminOnly: true },
    { id: "operational-calendar", label: "Kalender Operasional KBM", icon: CalendarRange, adminOnly: true },
    { id: "education-calendar-admin", label: "Input Kalender Pendidikan", icon: CalendarPlus2, adminOnly: true },
    { id: "schedule-control-center", label: "Versi & Konflik Jadwal", icon: GitBranch, adminOnly: true },

    { id: "management-analytics", label: "Management Analytics", icon: BarChart3, adminOnly: true, section: "Analitik & Rekap" },
    { id: "medical-records", label: "Rekam Medis", icon: ClipboardCheck, adminOnly: true },
    { id: "teacher-statistics", label: "Statistik Individu Guru", icon: BarChart2, adminOnly: true },
    { id: "tabel-jam-kosong", label: "Tabel Jam Kosong", icon: Table, adminOnly: true },
    { id: "jam-kosong-semua", label: "Jam Kosong Semua", icon: Users, adminOnly: true },
    { id: "rekap-guru", label: "Rekap Guru (Admin)", icon: ClipboardList, adminOnly: true },
    { id: "statistik", label: "Statistik Badal (Legacy)", icon: BarChart2, adminOnly: true },

    { id: "master-data", label: "Master Data", icon: Database, adminOnly: true, section: "Data & Impor" },
    { id: "temporary-classes", label: "Kelas Sementara", icon: GraduationCap, adminOnly: true },
    { id: "schedule-dated-import", label: "Impor Jadwal", icon: FileUp, adminOnly: true },
    { id: "schedule-import", label: "Import Jadwal Massal", icon: FileUp, adminOnly: true },
    { id: "schedule-syaikh-import", label: "Import Jadwal Syaikh", icon: Upload, adminOnly: true },

    // EX01A: exam preparation remains available from the regular admin sidebar.
    { id: "exam-periods", label: "Periode Ujian", icon: CalendarRange, adminOnly: true, section: "Ujian" },
    { id: "exam-import", label: "Import Jadwal Ujian", icon: FileUp, adminOnly: true },
    { id: "exam-leave-approval", label: "Persetujuan Izin (Ujian)", icon: ClipboardCheck, adminOnly: true },
    { id: "exam-badal", label: "Input Badal (Ujian)", icon: Users, adminOnly: true },
    { id: "exam-log", label: "Log Izin & WA (Ujian)", icon: History, adminOnly: true },
    { id: "exam-availability", label: "Tabel Jam Kosong (Ujian)", icon: Table, adminOnly: true },
    { id: "exam-controlling", label: "Controlling (Ujian)", icon: ClipboardList, adminOnly: true },
    { id: "exam-committee", label: "Panitia Ujian", icon: Users, adminOnly: true },
    { id: "exam-analytics", label: "Rekap Guru (Ujian)", icon: Table, adminOnly: true },
  ];

  const examNavItems = [
    {id: "exam-dashboard", label: "Dashboard Ujian", icon: Home, adminOnly: false, section: undefined},
    {id: "exam-supervisor-broadcast", label: "List Pengawas Hari Ini", icon: ClipboardList, adminOnly: true, section: undefined},
    {id: "exam-personal", label: "Jadwal Pribadi (Ujian)", icon: Calendar, adminOnly: false, section: "Jadwal"},
    {id: "exam-class", label: "Jadwal Kelas (Ujian)", icon: Layers, adminOnly: false, section: undefined},
    {id: "exam-room", label: "Jadwal Ruangan (Ujian)", icon: Building2, adminOnly: false, section: undefined},
    {id: "exam-leave", label: "Ajukan Izin (Ujian)", icon: ClipboardCheck, adminOnly: false, section: "Perizinan"},
    ...navItems.filter(item=>item.id === "medical-records" || item.id === "exam-periods" || item.id === "exam-import" || item.id === "exam-leave-approval" || item.id === "exam-badal" || item.id === "exam-availability" || item.id === "exam-log" || item.id === "exam-analytics" || item.id === "exam-committee" || item.id === "exam-controlling").map(item=>item.id==="medical-records"?{...item,section:"Analitik & Rekap"}:item),
  ];
  const visibleNavItems = (examMode ? examNavItems : navItems).filter(item=>canSeeWorkspaceItem(item, authReady && isAdmin, authReady && isExamCommittee)).map(item=>isExamCommittee&&item.id==="exam-log"?{...item,section:"Ujian"}:item);
  // Fetch the two most used pages quietly once the first screen is ready, so opening them has no empty moment.
  useEffect(() => {
    if (!snapshotLoaded) return;
    const timer = window.setTimeout(() => {
      JadwalLengkap.preload();
      JadwalKelas.preload();
    }, 1000);
    return () => window.clearTimeout(timer);
  }, [snapshotLoaded]);

  // Red number on "Jadwal Ruangan" for staff: room reservations that still wait for an answer.
  const [waitingRooms, setWaitingRooms] = useState(0);
  useEffect(() => {
    if (!authReady || !isAdmin) { setWaitingRooms(0); return; }
    if (activePage === "jadwal-ruangan") return; // That page reads the list itself and reports the number.
    let current = true;
    new RoomEventReservationsRepository().waitingRequests()
      .then(list => { if (current) setWaitingRooms(list.length); }).catch(() => {});
    return () => { current = false; };
  }, [authReady, isAdmin, activePage]);

  const activeNavItem = visibleNavItems.find(item => item.id === activePage && canSeeWorkspaceItem(item, isAdmin, isExamCommittee));
  const mobileShortcuts = visibleNavItems.filter(item => (examMode ? ["exam-dashboard", "exam-personal", "exam-room"] : isAdmin
    ? ["dashboard", "approval-izin", "input-pengganti"]
    : ["dashboard", "jadwal-lengkap", "jadwal-kelas", "ajukan-izin"]).includes(item.id));

  return (
    <div className="neo-shell flex h-screen w-full bg-slate-50 font-sans text-slate-900 overflow-hidden">
      
      {/* SIDEBAR NAVIGATION - DESKTOP & TABLET (COLLAPSIBLE) */}
      <aside className={`neo-sidebar hidden lg:flex flex-col shrink-0 min-h-0 ${isSidebarCollapsed ? "neo-sidebar--compact w-18" : "w-64"}`}>
        <div className={`flex flex-col h-full min-h-0 ${isSidebarCollapsed ? "p-2" : "p-3.5"}`}>
          <div className="flex-1 min-h-0 flex flex-col">
            <div className="neo-brand flex items-center justify-between mb-4">
              <div 
                onClick={() => {
                  setActivePage(examMode ? "exam-dashboard" : "dashboard");
                  setIsMobileMenuOpen(false);
                }}
                className={`flex items-center gap-3 cursor-pointer group ${isSidebarCollapsed ? "mx-auto justify-center" : ""}`}
                title="E-JADWAL AL-WILDAN 10"
              >
                <img 
                  src="/logo-al-wildan.png" 
                  alt="Logo Al-Wildan" 
                  className="w-10 h-10 object-contain shrink-0 transition-transform group-hover:scale-105"
                  referrerPolicy="no-referrer"
                />
                {!isSidebarCollapsed && (
                  <div className="flex flex-col min-w-0">
                    <h1 className="neo-brand-title text-lg font-black tracking-tight leading-none">NEO JADWAL</h1>
                    <span className="neo-brand-sub text-[9px] font-semibold tracking-tight leading-tight mt-1 uppercase">
                      AL-WILDAN 10 JAKARTA
                    </span>
                  </div>
                )}
              </div>

              {!isSidebarCollapsed && (
                <button
                  id="toggle-sidebar-collapse-btn"
                  onClick={() => setIsSidebarCollapsed(true)}
                  className="p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-100 transition-colors hidden lg:flex items-center justify-center shrink-0"
                  title={t("Sembunyikan Sidebar")}
                >
                  <PanelLeftClose className="w-5 h-5" />
                </button>
              )}
            </div>

            {isSidebarCollapsed && (
              <div className="mb-4 flex justify-center">
                <button
                  id="expand-sidebar-btn"
                  onClick={() => setIsSidebarCollapsed(false)}
                  className="p-2 rounded-xl bg-indigo-50 hover:bg-indigo-100 text-indigo-600 transition-colors"
                  title={t("Tampilkan Sidebar")}
                >
                  <PanelLeftOpen className="w-5 h-5" />
                </button>
              </div>
            )}

            <div className="flex flex-col gap-1 mb-2 shrink-0" role="group" aria-label={t("Pilih mode jadwal")}>
              <button type="button" disabled={!contextReady} aria-pressed={!examMode} onClick={()=>switchContext(false)} title={t("Mode Normal")} className={`rounded-lg px-2 py-2 text-xs font-bold flex items-center justify-center gap-1 ${!examMode?"bg-white text-slate-900":"text-white border border-white/30"}`}><BookOpen size={16}/><span className={isSidebarCollapsed&&!isMobileMenuOpen?"sr-only":"break-words"}><T>Mode Normal</T></span></button>
              <button type="button" disabled={!contextReady} aria-pressed={examMode} onClick={()=>switchContext(true)} title={t("Mode Ujian")} className={`rounded-lg px-2 py-2 text-xs font-bold flex items-center justify-center gap-1 ${examMode?"bg-orange-300 text-slate-900":"text-white border border-white/30"}`}><ClipboardList size={16}/><span className={isSidebarCollapsed&&!isMobileMenuOpen?"sr-only":"break-words"}><T>Mode Ujian</T></span></button>
            </div>
            <nav className="neo-nav space-y-1 flex-1 min-h-0 overflow-y-auto overscroll-contain pr-1 pb-4">
              {visibleNavItems.map((item) => {
                const Icon = item.icon;
                const isActive = activePage === item.id;
                const showItem = canSeeWorkspaceItem(item, isAdmin, isExamCommittee);
                // HF9: guests no longer see locked admin menus; login stays in the footer switch.
                if (!showItem) return null;

                return (
                  <React.Fragment key={item.id}>
                    {item.section && (
                      isSidebarCollapsed ? (
                        <div role="separator" aria-label={t(item.section)} title={t(item.section)} className="mx-2 my-3 border-t border-slate-200" />
                      ) : (
                        <div className="neo-nav-section px-3 pb-1 pt-4 text-[10px] font-bold uppercase tracking-[0.12em]"><span lang={language} dir={language === "ar" ? "rtl" : undefined}>{t(item.section)}</span></div>
                      )
                    )}
                  <button
                    id={`sidebar-nav-${item.id}`}
                    aria-current={isActive ? "page" : undefined}
                    aria-label={t(item.label)}
                    onClick={() => {
                      setActivePage(item.id as ActivePage);
                      setIsMobileMenuOpen(false);
                    }}
                    title={isSidebarCollapsed ? t(item.label) : undefined}
                    className={`neo-nav-item w-full flex ${
                      isSidebarCollapsed ? "items-center justify-center px-2 py-3" : "items-start gap-3 px-3 py-2 text-left"
                    } rounded-xl font-medium text-sm transition-all ${
                      isActive
                        ? "neo-nav-active font-semibold"
                        : "neo-nav-inactive"
                    }`}
                  >
                    <Icon className={`w-4 h-4 shrink-0 ${isSidebarCollapsed ? "" : "mt-0.5"} ${isActive ? "text-blue-600" : "text-slate-400"}`} />
                    {!isSidebarCollapsed && (
                      <>
                        {/* HF10: long labels wrap instead of being cut with "…". */}
                        <span className="min-w-0 whitespace-normal break-words leading-snug" lang={language} dir={language === "ar" ? "rtl" : undefined}>{t(item.label)}</span>
                      </>
                    )}
                    {item.id === "jadwal-ruangan" && waitingRooms > 0 && <span aria-label={`${waitingRooms} reservasi menunggu`} className="ml-auto shrink-0 rounded-full bg-red-600 px-1.5 text-[11px] font-black leading-5 text-white">{waitingRooms}</span>}
                  </button>
                  </React.Fragment>
                );
              })}
            </nav>
          </div>

          <div className="neo-sidebar-footer shrink-0 pt-2"><LanguageSelector compact={isSidebarCollapsed} /></div>
          {/* Admin Toggle Area — fixed footer; navigation above it scrolls independently. */}
          <div className={`neo-sidebar-footer shrink-0 pt-3 ${isSidebarCollapsed ? "flex flex-col items-center" : ""}`}>
            {isSidebarCollapsed ? (
              <button
                id="sidebar-admin-toggle-compact"
                onClick={() => {
                  if (staffSignedIn) {
                    void handleAdminLogout();
                  } else {
                    setShowLoginModal(true);
                  }
                }}
                className={`p-2 rounded-xl transition-colors ${
                  staffSignedIn ? "bg-blue-50 text-blue-700" : "bg-slate-100 text-slate-500 hover:text-slate-800"
                }`}
                title={staffSignedIn ? `Staf: ${adminUser?.nama || t("Aktif")} (Klik untuk keluar)` : t("Login Staf")}
              >
                <ShieldCheck className={`w-5 h-5 ${staffSignedIn ? "text-blue-600" : "text-slate-400"}`} />
              </button>
            ) : (
              <>
                <div className="flex items-center justify-between mb-2">
                  <span className="text-xs font-semibold text-slate-500">{isExamCommittee ? t("Panitia Ujian — Lihat Saja") : isAdmin ? t("Mode Staf Aktif") : t("Login Staf")}</span>
                  <button
                    id="sidebar-admin-toggle"
                    onClick={() => {
                      if (staffSignedIn) {
                        void handleAdminLogout();
                      } else {
                        setShowLoginModal(true);
                      }
                    }}
                    className={`w-9 h-5 rounded-full p-0.5 transition-colors duration-200 outline-none ${
                      staffSignedIn ? "bg-blue-600" : "bg-slate-200"
                    }`}
                    title={staffSignedIn ? t("Matikan Mode Admin") : t("Aktifkan Mode Admin")}
                  >
                    <div className={`bg-white w-4 h-4 rounded-full shadow-sm transform duration-200 ${
                      staffSignedIn ? "translate-x-4" : "translate-x-0"
                    }`} />
                  </button>
                </div>
                <p className="text-[10px] text-slate-400 font-medium truncate">
                  {staffSignedIn ? `${isExamCommittee?t("Panitia Ujian"):"Admin"}: ${adminUser?.nama || t("Aktif")}` : t("Khusus Admin, Wakasek & Panitia Ujian")}
                </p>
              </>
            )}
          </div>
        </div>
      </aside>

      {/* MOBILE SLIDE-OUT DRAWER */}
      {isMobileMenuOpen && (
        <div className="fixed inset-0 z-50 flex lg:hidden">
          {/* Backdrop */}
          <div 
            className="fixed inset-0 bg-slate-900/40 backdrop-blur-xs transition-opacity"
            onClick={() => setIsMobileMenuOpen(false)}
          />
          
          {/* Drawer content */}
          <div className="neo-sidebar neo-drawer relative flex w-72 max-w-[88vw] h-full min-h-0 flex-col p-4 shadow-2xl">
            <div className="neo-brand flex items-center justify-between mb-4">
              <div className="flex items-center gap-3 min-w-0">
                <img 
                  src="/logo-al-wildan.png" 
                  alt="Logo Al-Wildan" 
                  className="w-10 h-10 object-contain shrink-0"
                  referrerPolicy="no-referrer"
                />
                <div className="flex flex-col min-w-0">
                  <h1 className="neo-brand-title text-lg font-black tracking-tight leading-none">NEO JADWAL</h1>
                  <span className="neo-brand-sub text-[9px] font-semibold tracking-tight leading-tight mt-1 uppercase">
                    AL-WILDAN 10 JAKARTA
                  </span>
                </div>
              </div>
              <button
                id="close-mobile-menu-btn"
                aria-label={t("Sembunyikan Sidebar")}
                onClick={() => setIsMobileMenuOpen(false)}
                className="p-1 rounded-md text-slate-400 hover:text-slate-600 hover:bg-slate-100"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="flex flex-col gap-1 mb-2 shrink-0" role="group" aria-label={t("Pilih mode jadwal")}>
              <button type="button" disabled={!contextReady} aria-pressed={!examMode} onClick={()=>switchContext(false)} title={t("Mode Normal")} className={`rounded-lg px-2 py-2 text-xs font-bold flex items-center justify-center gap-1 ${!examMode?"bg-white text-slate-900":"text-white border border-white/30"}`}><BookOpen size={16}/><span className={isSidebarCollapsed&&!isMobileMenuOpen?"sr-only":"break-words"}><T>Mode Normal</T></span></button>
              <button type="button" disabled={!contextReady} aria-pressed={examMode} onClick={()=>switchContext(true)} title={t("Mode Ujian")} className={`rounded-lg px-2 py-2 text-xs font-bold flex items-center justify-center gap-1 ${examMode?"bg-orange-300 text-slate-900":"text-white border border-white/30"}`}><ClipboardList size={16}/><span className={isSidebarCollapsed&&!isMobileMenuOpen?"sr-only":"break-words"}><T>Mode Ujian</T></span></button>
            </div>
            <nav className="neo-nav space-y-1 flex-1 min-h-0 overflow-y-auto overscroll-contain pr-1 pb-4">
              {visibleNavItems.map((item) => {
                const Icon = item.icon;
                const isActive = activePage === item.id;
                const showItem = canSeeWorkspaceItem(item, isAdmin, isExamCommittee);
                // HF9: guests no longer see locked admin menus; login stays in the footer switch.
                if (!showItem) return null;

                return (
                  <React.Fragment key={item.id}>
                    {item.section && (
                      <div className="neo-nav-section px-3 pb-1 pt-4 text-[10px] font-bold uppercase tracking-[0.12em]"><span lang={language} dir={language === "ar" ? "rtl" : undefined}>{t(item.section)}</span></div>
                    )}
                  <button
                    id={`mobile-nav-${item.id}`}
                    aria-current={isActive ? "page" : undefined}
                    onClick={() => {
                      setActivePage(item.id as ActivePage);
                      setIsMobileMenuOpen(false);
                    }}
                    className={`neo-nav-item w-full flex items-start gap-3 px-3 py-2.5 text-left rounded-md font-medium text-sm transition-all ${
                      isActive
                        ? "neo-nav-active font-semibold"
                        : "neo-nav-inactive"
                    }`}
                  >
                    <Icon className="w-4 h-4 shrink-0 mt-0.5 text-slate-400" />
                    <span className="min-w-0 whitespace-normal break-words leading-snug" lang={language} dir={language === "ar" ? "rtl" : undefined}>{t(item.label)}</span>
                    {item.id === "jadwal-ruangan" && waitingRooms > 0 && <span aria-label={`${waitingRooms} reservasi menunggu`} className="ml-auto shrink-0 rounded-full bg-red-600 px-1.5 text-[11px] font-black leading-5 text-white">{waitingRooms}</span>}
                  </button>
                  </React.Fragment>
                );
              })}
            </nav>

            <div className="neo-sidebar-footer pt-3">
              <LanguageSelector />
              <div className="flex items-center justify-between mb-2">
                <span className="text-xs font-semibold text-slate-500">{isExamCommittee ? t("Panitia Ujian — Lihat Saja") : isAdmin ? t("Mode Staf Aktif") : t("Login Staf")}</span>
                <button
                  id="mobile-admin-toggle"
                  onClick={() => {
                    if (staffSignedIn) {
                      void handleAdminLogout();
                    } else {
                      setShowLoginModal(true);
                      setIsMobileMenuOpen(false);
                    }
                  }}
                  className={`w-9 h-5 rounded-full p-0.5 transition-colors duration-200 outline-none ${
                    staffSignedIn ? "bg-blue-600" : "bg-slate-200"
                  }`}
                >
                  <div className={`bg-white w-4 h-4 rounded-full shadow-sm transform duration-200 ${
                    staffSignedIn ? "translate-x-4" : "translate-x-0"
                  }`} />
                </button>
              </div>
              <p className="text-[10px] text-slate-400 font-medium">
                {staffSignedIn ? `${isExamCommittee?t("Panitia Ujian"):"Admin"}: ${adminUser?.nama || t("Aktif")}` : t("Khusus Admin, Wakasek & Panitia Ujian")}
              </p>
            </div>
          </div>
        </div>
      )}

      {/* MAIN VIEWPORT WRAPPER */}
      <div className="flex-1 min-w-0 flex flex-col h-full overflow-hidden">
        
        {/* GLOBAL TOP HEADER */}
        <header className="neo-topbar h-16 bg-white border-b border-slate-200 px-3 sm:px-5 md:px-7 flex items-center justify-between gap-2 sm:gap-4 shrink-0 z-30">
          
          <div className="flex min-w-0 flex-1 items-center gap-2 sm:gap-3">
            {/* Desktop / Tablet Sidebar Toggle Button */}
            <button
              id="topheader-toggle-sidebar-btn"
              onClick={() => setIsSidebarCollapsed(!isSidebarCollapsed)}
              className="hidden lg:flex p-1.5 rounded-lg text-slate-500 hover:text-slate-700 hover:bg-slate-100 transition-colors cursor-pointer"
              title={isSidebarCollapsed ? t("Tampilkan Sidebar Kiri") : t("Sembunyikan Sidebar Kiri")}
            >
              <PanelLeft className="w-5 h-5 text-slate-600" />
            </button>

            {/* Mobile menu trigger */}
            <button
              id="open-mobile-menu-btn"
              aria-label={t("Tampilkan Sidebar")}
              aria-expanded={isMobileMenuOpen}
              onClick={() => setIsMobileMenuOpen(true)}
              className="lg:hidden p-1.5 rounded-lg text-slate-500 hover:text-slate-700 hover:bg-slate-100"
            >
              <Menu className="w-6 h-6" />
            </button>

            {/* Local autocomplete state: typing must never recalculate App-wide schedules. */}
            {needsRegular ? <TeacherHeaderSearch teachers={teachers} selectedTeacher={selectedTeacher} onSelectTeacher={setSelectedTeacher} /> : <span className="text-xs font-semibold break-words"><T>{examMode ? "Mode Ujian" : "Ujian"}</T></span>}
          </div>

          {/* Header Right Content */}
          <div className="flex items-center gap-2 sm:gap-4 shrink-0">
            
            {/* Supabase is the ONLY live schedule database, regardless of Admin Mode. */}
            <button
              id="header-refresh-supabase-btn"
              onClick={() => { if(weeklyDraftDirty.current){window.alert("Simpan atau batalkan draf Multi Edit terlebih dahulu.");return;} void reloadExamContext(); if(needsRegular) void (isAdmin ? refreshFromSupabase() : refreshPublicSupabase(true)).catch(() => {}); else if(!examAdminPage) setExamRefresh(v=>v+1); }}
              disabled={(needsRegular && snapshotLoading)||examAdminPage}
              className="flex items-center gap-1.5 text-xs font-semibold px-2.5 py-1.5 sm:px-3 sm:py-2 rounded-lg bg-emerald-50 hover:bg-emerald-100 disabled:opacity-50 text-emerald-700 border border-emerald-200 shadow-xs transition-all"
              title={t(examAdminPage ? "Gunakan Muat Ulang Data pada panel ujian." : "Segarkan jadwal langsung dari Supabase")}
            >
              <RefreshCw className={`w-3.5 h-3.5 ${snapshotLoading ? "animate-spin" : ""}`} />
              <span className="hidden sm:inline"><T>{"Muat Ulang Data"}</T></span>
            </button>
            <span className="hidden sm:inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border bg-indigo-50 text-indigo-700 border-indigo-200 text-xs font-semibold" title="Semua jadwal bersumber dari Supabase">
              <Database className="w-3.5 h-3.5" /> Supabase
            </span>

            {/* Selected Teacher Pill Info */}
            {currentTeacherObj ? (
              <div className="flex items-center gap-3 pl-2 sm:pl-3 border-l border-slate-200">
                <div className="hidden md:block text-right">
                  <p className="text-xs font-bold text-slate-800 line-clamp-1 max-w-[140px]">{currentTeacherObj.nama}</p>
                  <p className="text-[10px] text-slate-500 truncate max-w-[140px]">
                    {currentTeacherObj.mapel_utama} • {currentTeacherObj.jenjang}
                  </p>
                </div>
                <div 
                  className="w-8 h-8 rounded-full bg-blue-100 border border-blue-200 text-blue-700 flex items-center justify-center text-xs font-bold shrink-0"
                  title={`${currentTeacherObj.nama} - ${currentTeacherObj.mapel_utama}`}
                >
                  {currentTeacherObj.nama[0]}
                </div>
              </div>
            ) : (
              <div className="flex items-center gap-3 pl-2 sm:pl-3 border-l border-slate-200 text-slate-400 text-xs italic hidden md:flex">
                <span>Pilih guru untuk memfilter</span>
              </div>
            )}

          </div>

        </header>

        {/* PAGE CONTENT CONTAINER */}
        <div className="neo-content flex-1 min-h-0 overflow-y-auto bg-slate-50 p-3 sm:p-5 md:p-7">
          <div className={`neo-page max-w-[1440px] mx-auto space-y-5 ${activePage === "dashboard" && !(isAdmin && staffWorkspace === "management") ? "neo-page-teacher" : ""}`}>
            <div className="neo-page-context flex items-center gap-2 text-xs font-semibold text-slate-500" aria-label={t("Navigasi Fitur Sistem")}>
              <Home className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
              <span>NEO JADWAL</span><ChevronRight className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
              <span className="text-slate-800 min-w-0 break-words" lang={language} dir={language === "ar" ? "rtl" : undefined}>{t(activeNavItem?.label || "Dashboard")}</span>
            </div>
            {needsRegular && contextReady && authReady && activePage === "dashboard" && (
              <section className="neo-hero" aria-labelledby="neo-workspace-heading">
                <div className="neo-hero-copy min-w-0">
                  <p className="neo-eyebrow">{t(isAdmin && staffWorkspace === "management" ? "Manajemen" : "Dashboard Guru")} · {new Intl.DateTimeFormat(language === "id" ? "id-ID" : language === "ar" ? "ar" : "en-GB", { dateStyle: "full", timeZone: "UTC" }).format(new Date(`${schoolToday}T00:00:00Z`))}</p>
                  <h2 id="neo-workspace-heading">{t(isAdmin && staffWorkspace === "management" ? "Operasional sekolah" : "Ruang kerja guru")}</h2>
                  <p className="neo-hero-description">{isAdmin && staffWorkspace === "management" ? t("Pantau kebutuhan operasional dan buka antrean kerja.") : selectedTeacher || t("Pilih guru untuk melihat jadwal dan tugas.")}</p>
                </div>
                <div className="neo-hero-actions">
                  {isAdmin && staffWorkspace === "management" ? <>
                    <button type="button" onClick={() => setActivePage("approval-izin")} className="neo-action neo-action-primary"><ShieldCheck className="w-4 h-4" aria-hidden="true" /> <T>{"Persetujuan Izin"}</T></button>
                    <button type="button" onClick={() => setActivePage("input-pengganti")} className="neo-action neo-action-secondary"><UserPlus className="w-4 h-4" aria-hidden="true" /> <T>{"Input Badal"}</T></button>
                  </> : <>
                    <button type="button" onClick={() => setActivePage("jadwal-lengkap")} className="neo-action neo-action-primary"><Calendar className="w-4 h-4" aria-hidden="true" /> <T>{"Jadwal Pribadi"}</T></button>
                    <button type="button" onClick={() => setActivePage("ajukan-izin")} className="neo-action neo-action-secondary"><ClipboardCheck className="w-4 h-4" aria-hidden="true" /> <T>{"Ajukan Izin"}</T></button>
                  </>}
                </div>
              </section>
            )}
            {contextReady&&authReady&&(activePage==='dashboard'||activePage==='exam-dashboard')&&<DailyLeaveNotice key={`daily-${schoolToday}-${isAdmin}`} slot={leaveSlot} onCount={setLeaveCount}
              docked={wideScreen && activePage === "dashboard" && !(isAdmin && staffWorkspace === "management") && snapshotLoaded && !snapshotLoading && !snapshotError}/>}
            {contextReady&&authReady&&activePage==='medical-records'&&(isAdmin?<Suspense fallback={<p>Memuat…</p>}><MedicalRecords/></Suspense>:<AdminOnlyFallback onBack={()=>setActivePage(examMode?'exam-dashboard':'dashboard')}/>)}
            {!contextReady||!authReady ? <LessonSkeleton label={t("Memuat halaman…")}/> : null}
            {contextError&&<div role="alert" className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900 break-words"><T>Informasi periode ujian belum dapat dimuat.</T> {contextError}</div>}
            {contextReady&&authReady&&!contextError&&activePage === "exam-supervisor-broadcast" && ((isAdmin || isExamCommittee) ? <Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><ExamSupervisorBroadcastWorkspace events={examEvents} today={schoolToday} refresh={examRefresh}/></Suspense> : <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/>)}
            {contextReady&&authReady&&isExamPage(activePage)&&!contextError&&<Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><ExamScheduleWorkspace page={activePage} events={examEvents} today={schoolToday} refresh={examRefresh} selectedTeacher={selectedTeacher} onTeacher={setSelectedTeacher} isAdmin={isAdmin}/></Suspense>}
            {contextReady&&authReady&&!contextError&&(activePage === "exam-leave" || activePage === "exam-leave-approval") && (activePage === "exam-leave-approval" && !isAdmin ? <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/> : <Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><React.Fragment key={activePage}><ExamLeaveWorkspace isAdmin={isAdmin} refresh={examRefresh} approval={activePage === "exam-leave-approval"} events={examEvents} today={schoolToday} selectedTeacher={selectedTeacher} onTeacher={setSelectedTeacher} onChanged={()=>setExamRefresh(v=>v+1)}/></React.Fragment></Suspense>)}
            {contextReady&&authReady&&!contextError&&activePage === "exam-controlling" && (isAdmin ? <Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><ExamControllingWorkspace events={examEvents} today={schoolToday}/></Suspense> : <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/>)}
            {contextReady&&authReady&&!contextError&&activePage === "exam-committee" && (isAdmin ? <Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><ExamCommitteeWorkspace today={schoolToday}/></Suspense> : <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/>)}
            {contextReady&&authReady&&!contextError&&activePage === "exam-analytics" && (staffSignedIn ? <Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><ExamAnalyticsWorkspace events={examEvents} today={schoolToday}/></Suspense> : <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/>)}
            {contextReady&&authReady&&!contextError&&activePage === "exam-log" && (staffSignedIn ? <Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><ExamLogWorkspace events={examEvents} today={schoolToday} readOnly={!isAdmin}/></Suspense> : <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/>)}
            {contextReady&&authReady&&!contextError&&(activePage === "exam-badal" || activePage === "exam-availability") && ((isAdmin || (isExamCommittee && activePage === "exam-availability")) ? <Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><React.Fragment key={activePage}><ExamBadalWorkspace events={examEvents} today={schoolToday} availability={activePage === "exam-availability"}/></React.Fragment></Suspense> : <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/>)}
            {contextReady&&authReady&&(activePage === "exam-periods" || activePage === "exam-import") && (isAdmin ? (<Suspense fallback={<p role="status"><T>Memuat halaman…</T></p>}><ExamFoundationAdmin page={activePage} onNavigate={setActivePage}/></Suspense>) : <AdminOnlyFallback onBack={()=>setActivePage(examMode?"exam-dashboard":"dashboard")}/>)}
            {needsRegular && snapshotError && (
              <div role="alert" className="rounded-2xl border border-red-300 bg-red-50 px-4 py-3 text-red-800 text-sm">
                <strong>Jadwal Supabase belum dapat dimuat.</strong> {snapshotError}
                <p className="mt-1">Tidak ada fallback ke Google Sheets atau jadwal lama. Tekan Muat Ulang Data untuk mencoba lagi.</p>
              </div>
            )}
            {needsRegular && versionNotice && !snapshotLoading && !snapshotError && (
              <p role="status" className="rounded-xl border border-amber-200 bg-amber-50 px-4 py-2 text-amber-900 text-sm">
                <T>{"Data jadwal berubah. Tekan Muat Ulang Data setelah menyelesaikan pekerjaan Anda."}</T>
              </p>
            )}
            {needsRegular && contextReady && authReady && (snapshotLoading || (!snapshotLoaded&&!snapshotError)) && <LessonSkeleton label="Memuat jadwal terkini dari Supabase…"/>}
            
            {needsRegular && historyLoading && <p role="status" className="rounded-xl border border-blue-100 bg-blue-50 px-4 py-2 text-blue-800 text-sm"><T>{"Memuat jadwal tanggal lama…"}</T></p>}
            {/* Never render a stale/empty schedule as if it were the live school timetable. */}
            {needsRegular && contextReady && authReady && snapshotLoaded && !snapshotLoading && !snapshotError && (<Suspense fallback={<p role="status" className="rounded-xl border border-blue-100 bg-blue-50 px-4 py-2 text-blue-800 text-sm"><T>{"Memuat halaman…"}</T></p>}>
            {/* Dynamic Page Routing. Hidden, not unmounted, while an older date loads: keeps the chosen week. */}
            <div className={historyLoading ? "hidden" : "space-y-5"}>
            {activePage === "dashboard" && isAdmin && (
              <div className="neo-workspace-switch" role="group" aria-label={t("Pilih ruang kerja")}>
                <button type="button" aria-pressed={staffWorkspace === "management"} onClick={() => setStaffWorkspace("management")}><BarChart3 size={17} aria-hidden="true"/><T>{"Manajemen"}</T></button>
                <button type="button" aria-pressed={staffWorkspace === "teacher"} onClick={() => setStaffWorkspace("teacher")}><Users size={17} aria-hidden="true"/><T>{"Dashboard Guru"}</T></button>
              </div>
            )}
            {activePage === "dashboard" && isAdmin && staffWorkspace === "management" && (
              <ManagementWorkspace teachers={teachers} logs={logs} schoolToday={schoolToday} onNavigate={setActivePage} onSelectTeacher={setSelectedTeacher}/>
            )}
            {activePage === "dashboard" && (!isAdmin || staffWorkspace === "teacher") && (
              <Dashboard 
                temporaryClasses={temporaryClasses}
                calendarAuthEpoch={calendarAuthEpoch}
                schoolToday={schoolToday}
                missingTaskCount={missingTeacherTaskCount}
                teachers={teachers}
                schedules={schedules}
                logs={logs}
                jadwalInsidental={jadwalInsidental}
                masterRuangan={masterRuangan}
                kalenderAkademik={kalenderAkademik}
                substituteConstraints={substituteConstraints}
                selectedTeacher={selectedTeacher}
                setSelectedTeacher={setSelectedTeacher}
                isAdmin={isAdmin}
                loadedFrom={loadedFrom}
                leaveCount={leaveCount}
                onLeaveSlot={setLeaveSlot}
                onShowDate={showScheduleDate}
                onEditSchedule={(items, options) => setScheduleEditorState({ items, initialDate: options?.initialDate, datedOnly: options?.datedOnly })}
                setPage={setActivePage}
              />
            )}

            {activePage === "ajukan-izin" && (
              <LeaveRequestForm
                teachers={teachers}
                schedules={schedules}
                logs={logs}
                jadwalInsidental={jadwalInsidental}
                kalenderAkademik={kalenderAkademik}
                selectedTeacher={selectedTeacher}
                driveBridgeUrl={apiUrl}
                onChanged={async () => { await refreshFromSupabase("operational"); }}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "lengkapi-tugas" && (
              <LateTaskCompletion
                teachers={teachers}
                logs={logs}
                selectedTeacher={selectedTeacher}
                setSelectedTeacher={setSelectedTeacher}
                driveBridgeUrl={apiUrl}
                schoolToday={schoolToday}
                onTaskCompleted={({ teacherName, scheduleDate, period, taskText }) => {
                  setLogs((current) => current.map((log) => (
                    log.tanggal === scheduleDate
                    && Number(log.jam_ke) === Number(period)
                    && log.guru_izin.trim().toLocaleLowerCase("id-ID") === teacherName.trim().toLocaleLowerCase("id-ID")
                      ? { ...log, tugas: taskText }
                      : log
                  )));
                }}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "approval-izin" && (
              isAdmin ? (
                <LeaveApprovalAdmin
                  teachers={teachers}
                  schedules={schedules}
                  logs={logs}
                  jadwalInsidental={jadwalInsidental}
                  kalenderAkademik={kalenderAkademik}
                  masterRuangan={masterRuangan}
                  substituteConstraints={substituteConstraints}
                  onChanged={async () => { await refreshFromSupabase("operational"); }}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "approved-leave-list" && (
              isAdmin ? (
                <ApprovedLeaveMaintenanceAdmin onChanged={async () => { await refreshFromSupabase("operational"); }} onBack={() => setActivePage("dashboard")} />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "action-center" && (
              isAdmin ? (
                <OperationalActionCenter
                  schedules={schedules}
                  incidentals={jadwalInsidental}
                  kalenderAkademik={kalenderAkademik}
                  logs={logs}
                  schoolToday={schoolToday}
                  onNavigate={setActivePage}
                  onSelectTeacher={(teacherName) => {
                    setSelectedTeacher(teacherName);
                  }}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "management-analytics" && (
              isAdmin ? (
                <ManagementAnalytics onBack={() => setActivePage("dashboard")} />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "teacher-statistics" && (
              isAdmin ? (
                <TeacherIndividualStatistics
                  teachers={teachers}
                  schedules={schedules}
                  incidentals={jadwalInsidental}
                  academicEvents={kalenderAkademik}
                  logs={logs}
                  initialTeacher={selectedTeacher}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "jadwal-lengkap" && (
              <JadwalLengkap 
                onShowDate={showScheduleDate}
                isAdmin={isAdmin}
                onEditSchedule={(items, options) => setScheduleEditorState({ items, ...options })}
                teachers={teachers}
                schedules={schedules}
                masterRuangan={masterRuangan}
                incidentals={jadwalInsidental}
                logs={logs}
                kalenderAkademik={kalenderAkademik}
                schoolToday={schoolToday}
                selectedTeacher={selectedTeacher}
                setSelectedTeacher={setSelectedTeacher}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "jadwal-kelas" && (
              <JadwalKelas 
                onShowDate={showScheduleDate}
                temporaryClasses={temporaryClasses}
                teachers={teachers}
                schedules={schedules}
                masterRuangan={masterRuangan}
                kalenderAkademik={kalenderAkademik}
                jadwalInsidental={jadwalInsidental}
                logs={logs}
                schoolToday={schoolToday}
                isAdmin={isAdmin}
                onEditSchedule={(items, options) => setScheduleEditorState({ items, initialDate: options?.initialDate, datedOnly: options?.datedOnly })}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "jadwal-ruangan" && (
              <JadwalRuangan 
                onShowDate={showScheduleDate}
                schedules={schedules}
                jadwalInsidental={jadwalInsidental}
                masterRuangan={masterRuangan}
                teachers={teachers}
                logs={logs}
                selectedTeacher={selectedTeacher}
                onWaitingRooms={setWaitingRooms}
                kalenderAkademik={kalenderAkademik}
                onChanged={async () => { await refreshFromSupabase(); }}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "guru-pengampu-kelas" && (
              <ListGuruKelas 
                teachers={teachers}
                schedules={schedules}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "list-mapel" && (
              <ListMapel 
                teachers={teachers}
                schedules={schedules}
                selectedTeacher={selectedTeacher}
                setSelectedTeacher={setSelectedTeacher}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "jam-kosong-individu" && (
              <JamKosongIndividu 
                teachers={teachers}
                schedules={schedules}
                selectedTeacher={selectedTeacher}
                setSelectedTeacher={setSelectedTeacher}
                onBack={() => setActivePage("dashboard")}
              />
            )}

            {activePage === "tabel-jam-kosong" && (
              isAdmin ? (
                <TabelJamKosong 
                  teachers={teachers}
                  schedules={schedules}
                  effectiveSnapshot={{teachers,schedules,logs,jadwalInsidental,kalenderAkademik,masterRuangan}}
                  today={schoolToday} canEdit={isAdmin} onDirty={setWeeklyDraftDirty}
                  onSaved={async()=>{await refreshFromSupabase();}}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "jam-kosong-semua" && (
              isAdmin ? (
                <JamKosongSemua 
                  teachers={teachers}
                  schedules={schedules}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "rekap-guru" && (
              isAdmin ? (
                <RekapGuru 
                  teachers={teachers}
                  schedules={schedules}
                  onBack={() => setActivePage("dashboard")}
                  setSelectedTeacher={setSelectedTeacher}
                  setActivePage={setActivePage}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "master-data" && (
              isAdmin ? (
                <AdminMasterData
                  onBack={() => setActivePage("dashboard")}
                  onRefreshSnapshot={async () => { await refreshFromSupabase(); }}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "temporary-classes" && (isAdmin ? <TemporaryClassAdmin today={schoolToday} classes={temporaryClasses} incidentals={jadwalInsidental} onBack={()=>setActivePage("dashboard")} onSaved={async()=>{await refreshFromSupabase();}}/> : <AdminOnlyFallback onBack={()=>setActivePage("dashboard")}/>)}
            {activePage === "schedule-dated-import" && (isAdmin ? <DatedScheduleImporter currentSchedules={schedules} onBack={()=>setActivePage("dashboard")} onPublished={async()=>{await refreshFromSupabase();}}/> : <AdminOnlyFallback onBack={()=>setActivePage("dashboard")}/>)}
            {activePage === "schedule-import" && (
              isAdmin ? (
                <ScheduleMassImporter
                  currentSchedules={schedules}
                  onBack={() => setActivePage("dashboard")}
                  onPublished={async () => { await refreshFromSupabase(); }}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}


            {activePage === "schedule-syaikh-import" && (
              isAdmin ? (
                <SyaikhScheduleMassImporter
                  schedules={schedules}
                  incidentals={jadwalInsidental}
                  onBack={() => setActivePage("dashboard")}
                  onPublished={async () => { await refreshFromSupabase(); }}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}


            {activePage === "schedule-incidental" && (
              isAdmin ? (
                <IncidentalScheduleAdmin
                  onEditSchedule={(items, options) => setScheduleEditorState({ items, ...options })}
                  schedules={schedules}
                  incidentals={jadwalInsidental}
                  logs={logs}
                  kalenderAkademik={kalenderAkademik}
                  onChanged={async () => { await refreshFromSupabase(); }}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "substitute-constraints" && (
              isAdmin ? (
                <SubstituteConstraintAdmin
                  teacherDetails={teachers}
                  schedules={schedules}
                  incidentals={jadwalInsidental}
                  logs={logs}
                  calendar={kalenderAkademik}
                  substituteConstraints={substituteConstraints}
                  onChanged={async () => {
                    await refreshFromSupabase("operational");
                  }}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "education-calendar" && (
              <EducationCalendar key={`edu-cal-${calendarAuthEpoch}`} authEpoch={calendarAuthEpoch} onBack={() => setActivePage("dashboard")} />
            )}

            {activePage === "education-calendar-admin" && (
              isAdmin ? (
                <EducationCalendarAdmin teachers={teachers} schedules={schedules} onBack={() => setActivePage("dashboard")} />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "operational-calendar" && (
              isAdmin ? (
                <OperationalCalendarV319Admin
                  teachers={teachers}
                  schedules={schedules}
                  incidentals={jadwalInsidental}
                  calendar={kalenderAkademik}
                  logs={logs}
                  onChanged={async () => { await refreshFromSupabase(); }}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}



            {activePage === "academic-calendar" && (
              isAdmin ? (
                <AcademicCalendarAdmin
                  onChanged={async () => { await refreshFromSupabase(); }}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "schedule-control-center" && (
              isAdmin ? (
                <ScheduleControlCenter
                  teachers={teachers}
                  logs={logs}
                  schoolToday={schoolToday}
                  schedules={schedules}
                  incidentals={jadwalInsidental}
                  kalenderAkademik={kalenderAkademik}
                  onChanged={async () => { await refreshFromSupabase(); }}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "input-pengganti" && (
              isAdmin ? (
                <InputGuruPengganti 
                  teachers={teachers}
                  schedules={schedules}
                  logs={logs}
                  jadwalInsidental={jadwalInsidental}
                  masterRuangan={masterRuangan}
                  kalenderAkademik={kalenderAkademik}
                  substituteConstraints={substituteConstraints}
                  onAddLogs={handleAddLogs}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "log-pengganti" && (
              isAdmin ? (
                <LogGuruPengganti 
                  logs={logs}
                  teachers={teachers}
                  onDeleteLog={handleDeleteLog}
                  onReplaceSubstitute={handleReplaceLogSubstitute}
                  onCorrectManualReason={handleCorrectManualReason}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}

            {activePage === "statistik" && (
              isAdmin ? (
                <StatistikGuruPengganti 
                  logs={logs}
                  onBack={() => setActivePage("dashboard")}
                />
              ) : (
                <AdminOnlyFallback onBack={() => setActivePage("dashboard")} />
              )
            )}
            </div>
            </Suspense>)}

          </div>

          {/* Minimalist Sub-Footer */}
          <div className="max-w-[1440px] mx-auto mt-12 pt-6 border-t border-slate-200/60 flex flex-col sm:flex-row items-center justify-between gap-4 text-[11px] text-slate-400">
            <p className="font-semibold text-slate-500">NEO JADWAL © 2026 • Istiqomah's House of Harmony Team & AL-WILDAN INTERNASIONAL ISLAMIC SCHOOL 10 JAKARTA</p>
            {(inMobilePreview || window.parent === window) && <button type="button" onClick={switchViewport} className={`neo-preview-footer-button ${inMobilePreview ? "" : "hidden md:inline-flex"}`} title={t("Beralih tampilan akan memuat ulang halaman.")}>
              {inMobilePreview ? <Monitor className="w-4 h-4" aria-hidden="true"/> : <Smartphone className="w-4 h-4" aria-hidden="true"/>}
              <T>{inMobilePreview ? "Kembali ke Desktop" : "Pratinjau Mobile"}</T>
            </button>}
          </div>
        </div>
        {/* Mobile shortcuts are navigation only: role gates and existing page handlers stay intact. */}
        <nav className="neo-mobile-bar lg:hidden" aria-label={t("Navigasi Fitur Sistem")}>
          {mobileShortcuts.map(item => {
            const Icon = item.icon;
            const label = item.id === "dashboard" ? "Dashboard" : item.label;
            return <button key={item.id} type="button" aria-current={activePage === item.id ? "page" : undefined} onClick={() => { setActivePage(item.id as ActivePage); setIsMobileMenuOpen(false); }}>
              <Icon className="w-5 h-5" aria-hidden="true" /><span lang={language} dir={language === "ar" ? "rtl" : undefined}>{t(label)}</span>
            </button>;
          })}
          <button type="button" aria-expanded={isMobileMenuOpen} onClick={() => setIsMobileMenuOpen(true)}><Menu className="w-5 h-5" aria-hidden="true" /><span>{t("Menu")}</span></button>
        </nav>
      </div>

      {scheduleEditorState && isAdmin && (
        <Suspense fallback={<div role="status" className="fixed inset-0 z-50 flex items-center justify-center bg-white/80">Memuat editor…</div>}>
        <ScheduleQuickEditor
          items={scheduleEditorState.items}
          allSchedules={schedules}
          incidentals={jadwalInsidental}
          logs={logs}
          kalenderAkademik={kalenderAkademik}
          initialDate={scheduleEditorState.initialDate}
          datedOnly={scheduleEditorState.datedOnly}
          onClose={() => setScheduleEditorState(null)}
          onSaved={async () => { await refreshFromSupabase(); }}
        />
        </Suspense>
      )}

      {/* Inputs stay inside their own component: typing must not rerender App's schedule tree. */}
      {showLoginModal && (
        <AdminLoginModal
          onClose={() => setShowLoginModal(false)}
          onLogin={async (email, password) => {
            try {
              await signInWithPassword({ email: email.trim(), password });
              const context = await getCurrentUserContext();
              if(!context || !context.roles.some(role=>role === "ADMIN" || role === "WAKASEK" || role === "EXAM_COMMITTEE")) throw new Error("Session ADMIN/WAKASEK/Panitia Ujian Supabase diperlukan.");
              const committee = !context.roles.some(role=>role==="ADMIN"||role==="WAKASEK") && context.roles.includes("EXAM_COMMITTEE");
              setIsExamCommittee(committee);
              if(committee){manualContext.current={date:getSchoolTodayISO(),mode:"exam"};setExamMode(true);pageRef.current="exam-log";setActivePage("exam-log");}
              const matched: AdminAccount = { id: context.user.email || context.user.id, password: "", nama: context.displayName };
              if(needsRegular) setSnapshotLoading(true);
              setIsAdmin(!committee);
              setCalendarAuthEpoch(v => v + 1);
              setAdminUser(matched);
              localStorage.setItem("db_admin_user", JSON.stringify(matched));
              setShowLoginModal(false);
            } catch (err) {
              try { await signOut(); } catch { /* preserve original login error */ }
              // Failed admin login must restore public data and clear privileged snapshot.
              if(needsRegular) { try { await refreshPublicSupabase(true); } catch { /* preserve original login error */ } }
              throw err;
            }
          }}
        />
      )}

      {/* Custom Confirmation Modal */}
      {confirmDialog.isOpen && (
        <div className="fixed inset-0 z-[100] flex items-center justify-center p-4 bg-slate-900/60 backdrop-blur-sm animate-fade-in">
          <div className="bg-white rounded-2xl border border-slate-100 max-w-md w-full p-6 shadow-xl space-y-4">
            <div className="flex items-start gap-3">
              <div className="p-2 bg-amber-50 text-amber-600 rounded-xl border border-amber-100">
                <ShieldAlert className="w-5 h-5" />
              </div>
              <div>
                <h3 className="text-base font-bold text-slate-800">{confirmDialog.title}</h3>
                <p className="text-slate-500 text-xs mt-1.5 leading-relaxed">
                  {confirmDialog.message}
                </p>
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <button
                id="confirm-cancel-btn"
                onClick={() => setConfirmDialog(prev => ({ ...prev, isOpen: false }))}
                className="px-3.5 py-2 hover:bg-slate-100 text-slate-600 font-semibold text-xs rounded-xl transition-all"
              >
                <T>{"Batal"}</T>
              </button>
              <button
                id="confirm-ok-btn"
                onClick={confirmDialog.onConfirm}
                className="px-4 py-2 bg-red-600 hover:bg-red-700 text-white font-bold text-xs rounded-xl transition-all shadow-sm"
              >
                Ya, Lanjutkan
              </button>
            </div>
          </div>
        </div>
      )}

    </div>
  );
}

function AdminOnlyFallback({ onBack }: { onBack: () => void }) {
  return (
    <div className="bg-white rounded-2xl border border-slate-200 p-8 text-center max-w-md mx-auto shadow-sm my-8">
      <div className="w-16 h-16 bg-red-50 text-red-600 rounded-full flex items-center justify-center mx-auto mb-4 border border-red-100">
        <ShieldAlert className="w-8 h-8" />
      </div>
      <h3 className="text-lg font-bold text-slate-800 mb-2">Akses Terbatas: Admin Only</h3>
      <p className="text-slate-500 text-sm mb-6 leading-relaxed">
        Halaman ini memerlukan hak akses Administrator. Silakan masuk terlebih dahulu melalui tombol Admin di menu navigasi sebelum membuka halaman ini.
      </p>
      <button
        onClick={onBack}
        className="w-full bg-slate-800 hover:bg-slate-700 text-white font-bold py-2.5 px-4 rounded-xl transition-all"
      >
        <T>{"Kembali ke Dashboard"}</T>
      </button>
    </div>
  );
}
