import { Schema, model, models, Model } from 'mongoose';

export type AdminOtpPurposeType = 'LOGIN' | 'RESET_PASSWORD';

export interface IAdminOtp {
  email: string;
  purpose: AdminOtpPurposeType;
  codeHash: string;
  expiresAt: Date;
  consumedAt?: Date | null;
  createdAt: Date;
}

const AdminOtpSchema = new Schema<IAdminOtp>(
  {
    email: {
      type: String,
      required: true,
      lowercase: true,
      trim: true,
      index: true,
    },
    purpose: {
      type: String,
      enum: ['LOGIN', 'RESET_PASSWORD'],
      required: true,
    },
    codeHash: {
      type: String,
      required: true,
    },
    expiresAt: {
      type: Date,
      required: true,
    },
    consumedAt: {
      type: Date,
      default: null,
    },
  },
  {
    collection: 'admin_otps',
    timestamps: { createdAt: true, updatedAt: false },
  }
);

AdminOtpSchema.index({ email: 1, purpose: 1 });

export const AdminOtpMongoModel: Model<IAdminOtp> =
  (models.AdminOtp as Model<IAdminOtp>) || model<IAdminOtp>('AdminOtp', AdminOtpSchema);
