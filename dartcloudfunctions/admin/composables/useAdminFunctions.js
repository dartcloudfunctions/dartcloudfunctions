import { ref } from "vue";
import { getFunctionById, getFunctionsByUser } from "@/services/adminFunctionsApi";

export function useAdminFunctions() {
  const functions = ref([]);
  const selectedFunction = ref(null);
  const loading = ref(false);
  const error = ref(null);

  const fetchFunctionsByUser = async (userId) => {
    try {
      loading.value = true;
      const res = await getFunctionsByUser(userId);
      functions.value = res.data.data || [];
    } catch (e) {
      error.value = "Failed to load functions";
    } finally {
      loading.value = false;
    }
  };

  const fetchFunctionById = async (id) => {
    try {
      const res = await getFunctionById(id);
      selectedFunction.value = res.data.data;
    } catch (e) {
      error.value = "Failed to load function details";
    }
  };

  return {
    functions,
    selectedFunction,
    loading,
    error,
    fetchFunctionsByUser,
    fetchFunctionById
  };
}
