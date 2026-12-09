import adminApi from "@/services/adminApi";

export const useAdmins = () => {
  const fetchAdmins = async () => {
    const res = await adminApi.get("/api/v1/admin/admins");
    return res.data?.admins || [];
  };

  const updateAdminRole = async (userId: string, role: string) => {
    const res = await adminApi.patch(`/api/v1/admin/admins/${userId}/role`, {
      role,
    });
    return res.data?.data;
  };

  const deactivateAdmin = async (userId: string) => {
    const res = await adminApi.patch(
      `/api/v1/admin/admins/${userId}/deactivate`,
    );
    return res.data?.data;
  };

  const activateAdmin = async (userId: string) => {
    const res = await adminApi.patch(`/api/v1/admin/admins/${userId}/activate`);
    return res.data?.data;
  };

  return {
    fetchAdmins,
    updateAdminRole,
    deactivateAdmin,
    activateAdmin,
  };
};
