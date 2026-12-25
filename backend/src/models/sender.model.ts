import { Schema, model, models, Model } from 'mongoose';

export interface IMongoSender {
  _id: string;
  id?: string;
  senderCode: string;
  senderName?: string | null;
  createdAt: Date;
  updatedAt: Date;
}

const SenderSchema = new Schema<IMongoSender>(
  {
    senderCode: {
      type: String,
      required: true,
      unique: true,
      index: true,
    },
    senderName: {
      type: String,
      default: null,
    },
  },
  {
    collection: 'senders',
    timestamps: true,
  }
);

export const SenderMongoModel: Model<IMongoSender> =
  (models.Sender as Model<IMongoSender>) || model<IMongoSender>('Sender', SenderSchema);
