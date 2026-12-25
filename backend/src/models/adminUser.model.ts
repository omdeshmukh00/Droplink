import { Schema, model, models, Model } from 'mongoose';

export type AdminRoleType = 'MAIN_ADMIN' | 'ADMIN' | 'MANAGER' | 'VIEWER';
export type AdminStatusType = 'ACTIVE' | 'INVITED' | 'SUSPENDED' | 'BANNED';

export interface IAdminUser {
  id?: string;
  email: string;
  passwordHash: string;
  role: AdminRoleType;
  isMainAdmin: boolean;
  status: AdminStatusType;
  totpSecret?: string | null;
  totpVerified: boolean;
  invitedBy?: string | null;
  lastLoginAt?: Date | null;
  createdAt: Date;
  updatedAt: Date;
}

const AdminUserSchema = new Schema<IAdminUser>(
  {
    email: {
      type: String,
      required: true,
      unique: true,
      lowercase: true,
      trim: true,
      index: true,
    },
    passwordHash: {
      type: String,
      required: true,
    },
    role: {
      type: String,
      enum: ['MAIN_ADMIN', 'ADMIN', 'MANAGER', 'VIEWER'],
      default: 'VIEWER',
      index: true,
    },
    isMainAdmin: {
      type: Boolean,
      default: false,
    },
    status: {
      type: String,
      enum: ['ACTIVE', 'INVITED', 'SUSPENDED', 'BANNED'],
      default: 'ACTIVE',
      index: true,
    },
    totpSecret: {
      type: String,
      default: null,
    },
    totpVerified: {
      type: Boolean,
      default: false,
    },
    invitedBy: {
      type: String,
      default: null,
    },
    lastLoginAt: {
      type: Date,
      default: null,
    },
  },
  {
    collection: 'admin_users',
    timestamps: true,
  }
);

export const AdminUserMongoModel: Model<IAdminUser> =
  (models.AdminUser as Model<IAdminUser>) || model<IAdminUser>('AdminUser', AdminUserSchema);
