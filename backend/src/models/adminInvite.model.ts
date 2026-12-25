import { Schema, model, models, Model } from 'mongoose';
import type { AdminRoleType } from './adminUser.model';

export type AdminInviteStatusType = 'PENDING' | 'ACCEPTED' | 'REVOKED' | 'EXPIRED';

export interface IAdminInvite {
  token: string;
  email: string;
  role: AdminRoleType;
  invitedBy: string;
  status: AdminInviteStatusType;
  expiresAt: Date;
  acceptedAt?: Date | null;
  createdAt: Date;
  updatedAt: Date;
}

const AdminInviteSchema = new Schema<IAdminInvite>(
  {
    token: {
      type: String,
      required: true,
      unique: true,
      index: true,
    },
    email: {
      type: String,
      required: true,
      lowercase: true,
      trim: true,
      index: true,
    },
    role: {
      type: String,
      enum: ['MAIN_ADMIN', 'ADMIN', 'MANAGER', 'VIEWER'],
      default: 'VIEWER',
    },
    invitedBy: {
      type: String,
      required: true,
    },
    status: {
      type: String,
      enum: ['PENDING', 'ACCEPTED', 'REVOKED', 'EXPIRED'],
      default: 'PENDING',
      index: true,
    },
    expiresAt: {
      type: Date,
      required: true,
    },
    acceptedAt: {
      type: Date,
      default: null,
    },
  },
  {
    collection: 'admin_invites',
    timestamps: true,
  }
);

export const AdminInviteMongoModel: Model<IAdminInvite> =
  (models.AdminInvite as Model<IAdminInvite>) || model<IAdminInvite>('AdminInvite', AdminInviteSchema);
