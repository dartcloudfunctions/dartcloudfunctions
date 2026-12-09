export interface InviteAdminPayload {
  email: string;
  role: "admin" | "viewer";
}

import adminApi from "@/services/adminApi";

const MISSING_PUBLIC_APP_BASE_URL_ERROR = "Missing required public frontend origin";
const MISSING_ADMIN_APP_BASE_URL_ERROR = "ADMIN_APP_BASE_URL";

const normalizeInvitationError = (error: any) => {
  const backendMessage =
    error?.response?.data?.error ||
    error?.response?.data?.message ||
    error?.data?.error ||
    error?.data?.message ||
    error?.statusMessage ||
    error?.message ||
    "";

  if (backendMessage.includes(MISSING_PUBLIC_APP_BASE_URL_ERROR)) {
    return new Error(
      "Invite sending is blocked because the backend is missing its public app URL configuration. Set `PUBLIC_APP_BASE_URL` or `APP_BASE_URL` on the API service."
    );
  }

  if (backendMessage.includes(MISSING_ADMIN_APP_BASE_URL_ERROR)) {
    return new Error(
      "Admin invite sending is blocked because the backend is missing `ADMIN_APP_BASE_URL`."
    );
  }

  return new Error(backendMessage || "Something went wrong");
};

export const useAdminInvitations = () => {
  const inviteAdmin = async (payload: InviteAdminPayload) => {
    try {
      const response = await adminApi.post("/api/v1/admin/invitations", payload);
      return response.data?.data || response.data;
    } catch (error: any) {
      throw normalizeInvitationError(error);
    }
  };

  const fetchPendingInvitations = async () => {
    try {
      const response = await adminApi.get("/api/v1/admin/invitations");
      return response.data?.data || [];
    } catch (error: any) {
      throw normalizeInvitationError(error);
    }
  };

  const resendInvitation = async (email: string) => {
    try {
      const response = await adminApi.post("/api/v1/admin/invitations/resend", {
        email,
      });
      return response.data?.data || response.data;
    } catch (error: any) {
      throw normalizeInvitationError(error);
    }
  };

  const revokeInvitation = async (email: string) => {
    try {
      const response = await adminApi.delete("/api/v1/admin/invitations", {
        data: { email },
      });
      return response.data?.data || response.data;
    } catch (error: any) {
      throw normalizeInvitationError(error);
    }
  };

  return {
    inviteAdmin,
    fetchPendingInvitations,
    resendInvitation,
    revokeInvitation,
  };
};
