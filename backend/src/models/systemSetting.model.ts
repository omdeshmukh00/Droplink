import { Schema, model, models, Model } from 'mongoose';

export interface ISystemSetting {
  key: string;
  aiEnabled: boolean;
  maintenanceAll: boolean;
  disableSend: boolean;
  disableReceive: boolean;
  disableBulk: boolean;
  maintenanceMessage?: string | null;
  aiTotalRequests: number;
  aiSuccessCount: number;
  aiErrorCount: number;
  aiWebRequests: number;
  aiAndroidRequests: number;
  lastAiUsedAt?: Date | null;
  updatedBy?: string | null;
  createdAt: Date;
  updatedAt: Date;
}

const SystemSettingSchema = new Schema<ISystemSetting>(
  {
    key: {
      type: String,
      required: true,
      unique: true,
      default: 'global',
    },
    aiEnabled: {
      type: Boolean,
      default: true,
    },
    maintenanceAll: {
      type: Boolean,
      default: false,
    },
    disableSend: {
      type: Boolean,
      default: false,
    },
    disableReceive: {
      type: Boolean,
      default: false,
    },
    disableBulk: {
      type: Boolean,
      default: false,
    },
    maintenanceMessage: {
      type: String,
      default: null,
    },
    aiTotalRequests: {
      type: Number,
      default: 0,
    },
    aiSuccessCount: {
      type: Number,
      default: 0,
    },
    aiErrorCount: {
      type: Number,
      default: 0,
    },
    aiWebRequests: {
      type: Number,
      default: 0,
    },
    aiAndroidRequests: {
      type: Number,
      default: 0,
    },
    lastAiUsedAt: {
      type: Date,
      default: null,
    },
    updatedBy: {
      type: String,
      default: null,
    },
  },
  {
    collection: 'system_settings',
    timestamps: true,
  }
);

export const SystemSettingMongoModel: Model<ISystemSetting> =
  (models.SystemSetting as Model<ISystemSetting>) || model<ISystemSetting>('SystemSetting', SystemSettingSchema);
