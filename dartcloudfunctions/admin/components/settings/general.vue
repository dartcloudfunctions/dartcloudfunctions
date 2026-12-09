<template>
  <div class="">
    <div class="flex gap-2">
      <img src="/assets/images/genralb.png" alt="" class="h-7 w-7" />
      <h2 class="text-2xl  mb-6">General Settings</h2>
    </div>
    <div class="mb-6 grid grid-cols-12 gap-6">
      <div class="col-span-12 md:col-span-5">
        <p class="text-sm ">Avatar</p>
        <p class="text-sm text-gray-500 mb-2">Update full name</p>
      </div>
      <div class="col-span-12 md:col-span-7">
        <div class="flex items-center space-x-4">
  <!-- Avatar Preview -->
  <div>
    <img
      v-if="previewImage"
      :src="previewImage"
      alt="Avatar preview"
      class="w-20 h-20 rounded-full object-cover border border-gray-300 shadow-sm"
    />
  </div>

  <!-- Hidden File Input -->
  <input
    ref="fileInput"
    type="file"
    accept="image/png, image/jpeg"
    class="hidden"
    @change="handleFileUpload"
  />

  <!-- Upload Button -->
  <button
    type="button"
    @click="triggerFileInput"
    class="px-4 py-2 bg-white border border-[#E1E4EA] rounded-[8px] text-sm hover:bg-gray-50"
  >
    Upload Image
  </button>

  <!-- Remove Image Button -->
  <button
    type="button"
    @click="removeImage"
    class="px-3 py-2 bg-white border border-[#E1E4EA] rounded-[8px] hover:bg-gray-50"
    title="Remove image"
  >
    <img src="/assets/images/del.png" alt="Delete" class="w-4 h-4" />
  </button>

    <button
    type="button"
    @click="uploadImage"
    class="px-4 py-2 bg-white border border-[#E1E4EA] rounded-[8px] text-sm hover:bg-gray-50"
  >
    Save
  </button>
</div>

        <p class="text-sm text-gray-400 mt-1 items-center flex text-center ml-8">
          We only support JPG, JPEG, or .PNG file. 1MB max.
        </p>
      </div>
    </div>
    <hr class="my-6" />

  <form @submit.prevent="submitForm">
    <div class="mb-6 grid grid-cols-12 gap-6">
      <div class="col-span-12 md:col-span-5">
        <p class="text-sm">Personal Information</p>
        <p class="text-sm text-gray-500 mb-4">Edit your personal information</p>
      </div>
      <div class="col-span-12 md:col-span-7">
        <div>
          <label class="block mb-1 text-sm font-medium flex">Full name <span class="text-red-500">*</span>
            <img src="/assets/images/ionic.png" alt="" class="h-5 w-5" />
          </label>
          <input v-model="form.displayName" type="text" class="w-full border border-[#E1E4EA] rounded-[8px] p-2" placeholder="Sophia Williams" />
        </div>
        <div>
          <label class="block mb-1 text-sm font-medium flex mt-3">Email <span class="text-red-500">*</span>
            <img src="/assets/images/ionic.png" alt="" class="h-5 w-5" />
          </label>
          <input v-model="form.email" type="email" class="w-full border border-[#E1E4EA] rounded-[8px] p-2" placeholder="sophia@aisocui.com" />
          <button type="button" class="mt-3 text-gray-500">+ Add another</button>
        </div>
      </div>
    </div>

    <hr class="my-6" />

    <div class="mb-6 grid grid-cols-12 gap-6">
      <div class="col-span-12 md:col-span-5">
        <p class="text-sm mb-1">Phone number</p>
        <p class="text-sm text-gray-500 mb-2">Update your phone number</p>
      </div>
      <div class="col-span-12 md:col-span-7">
        <label class="block mb-1 text-sm font-medium flex">Phone number <span class="text-red-500">*</span>
          <img src="/assets/images/ionic.png" alt="" class="h-5 w-5" />
        </label>
        <input v-model="form.phone" type="tel" class="w-full border border-[#E1E4EA] rounded-[8px] p-2" placeholder="+33 120 204 482" />
      </div>
    </div>

    <hr class="my-6" />

    <div class="mb-6 grid grid-cols-12 gap-6">
      <div class="col-span-12 md:col-span-5">
        <p class="text-sm mb-1">Language</p>
      </div>
      <div class="col-span-12 md:col-span-7">
        <label class="block mb-1 text-sm font-medium flex">Language <span class="text-red-500">*</span>
          <img src="/assets/images/ionic.png" alt="" class="h-5 w-5" />
        </label>
      <select v-model="form.language" class="w-full border border-[#E1E4EA] rounded-[8px] p-2">
  <option value="">--Select--</option>
  <option value="English">English</option>
  <option value="French">French</option>
</select>
      </div>
    </div>

    <hr class="my-6" />

    <button type="submit" class="bg-[#42489E] text-white px-4 py-2 rounded-[8px] flex items-center gap-2">Save</button>
  </form>
  </div>
</template>

<script setup lang="ts">
import { ref, onMounted } from "vue";
import { useToast } from "vue-toastification";
const toast = useToast();

const { $api } = useNuxtApp(); // Nuxt 3 runtime API

// ✅ User type
interface AuthUser {
  email: string;
  uid: string;
  tenantName?: string;
}

// ✅ Reactive refs
const authUser = ref<AuthUser | null>(null);

// ✅ Load authUser from localStorage
onMounted(() => {
  getCurrentUser();
  const rawAuthUser = localStorage.getItem("auth_user"); // key should match what's saved
  authUser.value = rawAuthUser ? JSON.parse(rawAuthUser) : null;
    if (authUser.value?.email) {
    form.value.email = authUser.value.email;
  }
 
});

// ✅ Form state
const form = ref({
  displayName: "",
  email: "",
  phone: "",
  language: "",
});

// ✅ Form submission handler
const submitForm = async () => {
  const { displayName, email, phone, language } = form.value;
 const uid = authUser.value?.uid;
  try {
    const res = await $api(`/api/users/${uid}`, {
      method: "PATCH",
      body: {
        displayName,
        email,
        phone,
        language
      },
    });
if(res){
 toast.success("Profile is updated successfully!");
 getCurrentUser();
}
  
  } catch (error: any) {
    console.error("Update error:", error?.data || error?.message);
    toast.error(error?.data?.message || "Update failed. Please try again.");
  }
};
const getCurrentUser = async () => {
 await new Promise(resolve => setTimeout(resolve, 10))
 const currentUser = await $api('/api/users/me', { method: 'GET' })
 
if (currentUser) {
  form.value.email = currentUser.email || "";
  form.value.displayName = currentUser.displayName || "";
  form.value.language = currentUser.language || "";
  form.value.phone = currentUser.phone || "";
}
}




// ✅ Image upload logic
const fileInput = ref<HTMLInputElement | null>(null);
const previewImage = ref<string | null>(null);
const imageFile = ref<File | null>(null);

const triggerFileInput = () => {
  fileInput.value?.click();
};

const handleFileUpload = (e: Event) => {
  const target = e.target as HTMLInputElement;
  const file = target.files?.[0];
  if (!file) return;

  const isValid = file.type.startsWith("image/") && file.size <= 1024 * 1024;
  if (!isValid) {
    toast.error("Please select a valid image file (JPG/PNG, max 1MB).");
    return;
  }

  imageFile.value = file;

  const reader = new FileReader();
  reader.onload = (e) => {
    previewImage.value = e.target?.result as string;
  };
  reader.readAsDataURL(file);
};

const removeImage = () => {
  imageFile.value = null;
  previewImage.value = null;
  if (fileInput.value) {
    fileInput.value.value = "";
  }
};

// ✅ Function to upload the image file to the backend
const uploadImage = async () => {
  if (!imageFile.value) {
    toast.error("Please select an image to upload.");
    return;
  }

  const uid = authUser.value?.uid; // assuming you have this from localStorage

  if (!uid) {
    toast.error("User ID not found.");
    return;
  }

  const formData = new FormData();
  formData.append("file", imageFile.value); // match the field name used in Insomnia
  try {
    const res = await $api(`/api/users/${uid}/avatar`, {
      method: "POST",
      body: formData,
    });

    toast.success("Avatar uploaded successfully!");
 
  } catch (error: any) {
    console.error("Image upload error:", error);
    toast.error(error?.data?.message || "Image upload failed.");
  }
};
</script>

