import { requireSupabaseClient } from '../supabase/client';
import { isExamDataSummary, type ExamDataSummary, type ExamDraftData } from '../../domain/examData';
import { examDraftValid, type ExamEvent, type ExamEventDraft } from '../../domain/examFoundation';
export class ExamFoundationRepository {
  async listEvents(): Promise<ExamEvent[]> {
    const {data,error} = await requireSupabaseClient().from('ejadwal_exam_events').select('id,title,date_start,date_end,status,updated_at').order('date_start',{ascending:false}).order('id').limit(101);
    if(error) throw new Error(error.message);
    return (data || []) as ExamEvent[];
  }
  async saveDraft(input: ExamEventDraft): Promise<void> {
    if(!examDraftValid(input)) throw new Error('Periode ujian tidak valid.');
    const {error} = await requireSupabaseClient().rpc('ejadwal_save_exam_draft_v1',{
      p_id: input.id || null, p_title: input.title.trim(), p_date_start: input.date_start, p_date_end: input.date_end, p_expected_updated_at: input.updated_at || null,
    });
    if(error) throw new Error(error.message);
  }
  async updatePublished(input: ExamEventDraft): Promise<void> {
    if(!input.id||!examDraftValid(input)) throw new Error('Periode ujian tidak valid.');
    const {error}=await requireSupabaseClient().rpc('ejadwal_update_published_exam_period_v1',{
      p_event_id:input.id,p_title:input.title.trim(),p_date_start:input.date_start,p_date_end:input.date_end,p_expected_updated_at:input.updated_at,p_reviewed:true,
    });
    if(error)throw new Error(error.message);
  }

}

// EX01B: scoped exam summary and atomic normalized draft write contract for EX02A.
export class ExamDataRepository {
  async summary(eventId: string): Promise<ExamDataSummary> {
    const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_draft_summary_v1',{p_event_id:eventId});
    if(error)throw new Error(error.message);
    if(!isExamDataSummary(data,eventId)||data.controlling===undefined||data.supervisor_schema!==2)throw new Error('Ringkasan data ujian tidak valid.');
    return data;
  }
  async importPublished(eventId:string,expectedUpdatedAt:string,payload:ExamDraftData,confirmed:boolean):Promise<string>{
    const {data,error}=await requireSupabaseClient().rpc('ejadwal_import_exam_dates_v1',{p_event_id:eventId,p_expected_updated_at:expectedUpdatedAt,p_payload:payload,p_confirm_overwrite:confirmed,p_reviewed:confirmed});
    if(error)throw new Error(error.message);
    if(typeof data!=='string'||!Number.isFinite(Date.parse(data)))throw new Error('Invalid import version');
    return data;
  }
  async replaceDraft(eventId: string,expectedUpdatedAt: string,payload: ExamDraftData): Promise<string> {
    const {data,error}=await requireSupabaseClient().rpc('ejadwal_replace_exam_draft_data_v2',{p_event_id:eventId,p_expected_updated_at:expectedUpdatedAt,p_payload:payload});
    if(error)throw new Error(error.message);
    if(typeof data!=='string'||!Number.isFinite(Date.parse(data)))throw new Error('Respons versi draft tidak valid. Muat ulang sebelum mencoba lagi.');
    return data;
  }
}
