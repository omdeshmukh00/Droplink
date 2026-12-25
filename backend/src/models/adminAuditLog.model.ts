import { Schema, model, models, Model } from 'mongoose';

export interface IAdminAuditLog {
  adminEmail: string;
  action: string;
  method?: string | null;
  status: 'SUCCESS' | 'FAILED';
  ipAddress?: string | null;
  userAgent?: string | null;
  details?: Record<string, unknown> | null;
  createdAt: Date;
}

const AdminAuditLogSchema = new Schema<IAdminAuditLog>(
  {
    adminEmail: {
      type: String,
      required: true,
      lowercase: true,
      trim: true,
      index: true,
    },
    action: {
      type: String,
      required: true,
    },
    method: {
      type: String,
      default: null,
    },
    status: {
      type: String,
      enum: ['SUCCESS', 'FAILED'],
      default: 'SUCCESS',
    },
    ipAddress: {
      type: String,
      default: null,
    },
    userAgent: {
      type: String,
      default: null,
    },
    details: {
      type: Schema.Types.Mixed,
      default: null,
    },
  },
  {
    collection: 'admin_audit_logs',
    timestamps: { createdAt: true, updatedAt: false },
  }
);

AdminAuditLogSchema.index({ createdAt: -1 });

export const AdminAuditLogMongoModel: Model<IAdminAuditLog> =
  (models.AdminAuditLog as Model<IAdminAuditLog>) || model<IAdminAuditLog>('AdminAuditLog', AdminAuditLogSchema);
