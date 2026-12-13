import type { PublicLeaveSubmissionPayload } from "../../domain/leaveRequest";

export interface PublicLeaveSubmitResult {
  requestId: string;
  requestCode: string;
  status: "SUBMITTED" | string;
  slotCount: number;
  teachingSlotCount: number;
  freePeriodCount: number;
  taskUploadToken: string;
  taskUploadExpiresAt: string;
  taskCount: number;
  /** JPs reclassified to FREE by the server because no active teaching exists. */
  convertedFreePeriods?: number[];
}

export interface PublicLeaveRepository {
  submit(payload: PublicLeaveSubmissionPayload): Promise<PublicLeaveSubmitResult>;
}
