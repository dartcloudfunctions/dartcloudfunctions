import adminApi from "@/services/adminApi";

export const getFunctionById = (functionId) => {
  return adminApi.get(`/api/v1/admin/functions/${functionId}`);
};

export const getFunctionsByUser = (userId) => {
  return adminApi.get(`/api/v1/admin/users/${userId}/functions`);
};