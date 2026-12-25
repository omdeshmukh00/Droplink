"use client";

import { useState, useEffect } from 'react';
import axios from 'axios';
import { getApiUrl } from '@/config/api';
import { socketClient } from '@/services/socketClient';

export interface SystemMaintenanceState {
  all: boolean;
  send: boolean;
  receive: boolean;
  bulk: boolean;
  message: string;
}

export interface SystemStatusState {
  aiEnabled: boolean;
  aiConfigured: boolean;
  model: string;
  maintenance: SystemMaintenanceState;
  loaded: boolean;
}

const DEFAULT_STATUS: SystemStatusState = {
  aiEnabled: true,
  aiConfigured: true,
  model: 'gemini-3.5-flash-lite',
  maintenance: {
    all: false,
    send: false,
    receive: false,
    bulk: false,
    message: 'This DropLink module is temporarily under maintenance by the administrator.',
  },
  loaded: false,
};

export function useSystemStatus(): SystemStatusState {
  const [status, setStatus] = useState<SystemStatusState>(DEFAULT_STATUS);

  useEffect(() => {
    let active = true;

    const fetchStatus = async () => {
      try {
        const res = await axios.get<{
          success: boolean;
          data?: {
            aiEnabled?: boolean;
            aiConfigured?: boolean;
            model?: string;
            maintenance?: Partial<SystemMaintenanceState>;
          };
        }>(`${getApiUrl()}/system/status`, { timeout: 8000 });

        if (!active || !res.data?.success || !res.data?.data) return;
        const d = res.data.data;
        setStatus((prev) => ({
          aiEnabled: d.aiEnabled !== false,
          aiConfigured: d.aiConfigured !== false,
          model: d.model || prev.model,
          maintenance: {
            all: Boolean(d.maintenance?.all),
            send: Boolean(d.maintenance?.send),
            receive: Boolean(d.maintenance?.receive),
            bulk: Boolean(d.maintenance?.bulk),
            message: d.maintenance?.message || prev.maintenance.message,
          },
          loaded: true,
        }));
      } catch {
        if (active) {
          setStatus((prev) => ({ ...prev, loaded: true }));
        }
      }
    };

    fetchStatus();

    const socket = socketClient.getSocket();
    const onUpdated = (payload: {
      aiEnabled?: boolean;
      maintenance?: Partial<SystemMaintenanceState>;
    }) => {
      if (!active || !payload) return;
      setStatus((prev) => ({
        ...prev,
        aiEnabled:
          typeof payload.aiEnabled === 'boolean' ? payload.aiEnabled : prev.aiEnabled,
        maintenance: payload.maintenance
          ? {
              all: Boolean(payload.maintenance.all),
              send: Boolean(payload.maintenance.send),
              receive: Boolean(payload.maintenance.receive),
              bulk: Boolean(payload.maintenance.bulk),
              message: payload.maintenance.message || prev.maintenance.message,
            }
          : prev.maintenance,
        loaded: true,
      }));
    };

    socket.on('system-config-updated', onUpdated);
    return () => {
      active = false;
      socket.off('system-config-updated', onUpdated);
    };
  }, []);

  return status;
}
