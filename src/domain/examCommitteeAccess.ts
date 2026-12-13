import type {ActivePage} from './models';
export const committeePages = ['exam-log','exam-availability','exam-analytics'] as const;
export function canSeeWorkspaceItem(item:{id:string;adminOnly:boolean},admin:boolean,committee:boolean):boolean {
 return !item.adminOnly || admin || (committee && ((committeePages as readonly string[]).includes(item.id)||item.id==='exam-supervisor-broadcast'));
}
// Preview may preserve a teacher page or permitted committee page, never an admin route.
const normalTeacherPages:readonly ActivePage[]=['dashboard','jadwal-lengkap','jadwal-kelas','jadwal-ruangan','education-calendar','ajukan-izin','lengkapi-tugas','guru-pengampu-kelas','list-mapel','jam-kosong-individu'];
const examTeacherPages:readonly ActivePage[]=['exam-dashboard','exam-personal','exam-class','exam-room','exam-leave'];
export function committeeLanding(page:ActivePage, explicitPreview:boolean):{page:ActivePage;examMode:boolean} {
 if(explicitPreview&&normalTeacherPages.includes(page))return {page,examMode:false};
 if(explicitPreview&&(examTeacherPages.includes(page)||(committeePages as readonly string[]).includes(page)||page==='exam-supervisor-broadcast'))return {page,examMode:true};
 return {page:'exam-log',examMode:true};
}
