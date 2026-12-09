<template>
    <div class="p-6">
      <h1 class="text-2xl font-semibold mb-4">Function Name</h1>
  
      <div class="flex gap-6">
        <!-- Code Preview Section -->
        <div class="flex-1 bg-gray-100 p-4 rounded-lg overflow-auto">
          <pre class="text-sm text-gray-800">
  <code>
  // Type some code ->
  
  console.log("o008 iILl g9qGCQ ~+=*");
  
  // Sample function
  function updateGutters(cm) {
    var gutters = cm.display.gutters,
        specs = cm.options.gutters;
  
    removeChildren(gutters);
  
    for (var i = 0; i  specs.length; i++) {
      var gutterClass = specs[i];
      var gElt = gutters.appendChild();
    }
  }
  </code>
          </pre>
        </div>
  
        <!-- Configuration Panel -->
        <div class="w-1/3 flex flex-col">
          <!-- Tabs -->
          <div class="flex border-b mb-4">
            <span 
              v-for="(tab, index) in tabs" 
              :key="index" 
              :class="['px-4 py-2 cursor-pointer', activeTab === tab ? 'text-blue-600 border-b-2 border-blue-600' : 'text-gray-500']"
              @click="activeTab = tab">
              {{ tab }}
            </span>
          </div>
  
          <!-- Function Configuration -->
          <div v-if="activeTab === 'Function Configuration'" class="space-y-4">
            <div>
              <label class="block text-sm font-medium text-gray-700">Runtime</label>
              <select v-model="runtime" class="mt-1 block w-full border-gray-300 rounded-md shadow-sm">
                <option value="dart">Dart</option>
              </select>
            </div>
  
            <div>
              <label class="block text-sm font-medium text-gray-700">Event Templates</label>
              <select v-model="eventTemplate" class="mt-1 block w-full border-gray-300 rounded-md shadow-sm">
                <option value="no-event">No Event</option>
              </select>
            </div>
  
            <div class="bg-gray-200 p-3 rounded-lg">
              <h3 class="text-sm font-semibold">Enhanced Templates</h3>
              <p class="text-xs text-gray-600">Http Template</p>
            </div>
  
            <div>
              <h3 class="text-sm font-semibold">Integration Templates</h3>
              <div class="flex items-center bg-gray-200 p-3 rounded-lg">
                <img 
                  src="https://upload.wikimedia.org/wikipedia/commons/thumb/8/8c/Calendly_logo.svg/2560px-Calendly_logo.svg.png" 
                  alt="Calendly" 
                  class="h-5 w-auto" />
              </div>
            </div>
  
            <div>
              <h3 class="text-sm font-semibold">Secret Providers</h3>
              <button class="w-full text-left text-blue-600">▼</button>
            </div>
  
            <div>
              <h3 class="text-sm font-semibold">Environment Variables</h3>
              <button class="w-full bg-gray-200 p-2 rounded-lg text-gray-600 hover:bg-gray-300">
                + Add New Variables
              </button>
            </div>
          </div>
  
          <!-- Domain Allowlist -->
          <div v-if="activeTab === 'Domain Allowlist'" class="text-gray-600">
            <p>Domain allowlist settings go here.</p>
          </div>
  
          <!-- Function Description -->
          <div v-if="activeTab === 'Function Description'" class="text-gray-600">
            <p>Function description details go here.</p>
          </div>
  
          <!-- Buttons -->
          <div class="flex justify-between mt-6">
            <button class="bg-gray-500 text-white px-4 py-2 rounded-lg">Close</button>
            <button class="bg-blue-600 text-white px-4 py-2 rounded-lg">Save</button>
          </div>
        </div>
      </div>
    </div>
  </template>
  
  <script>
  export default {
    data() {
      return {
        tabs: ["Function Configuration", "Domain Allowlist", "Function Description"],
        activeTab: "Function Configuration",
        runtime: "dart",
        eventTemplate: "no-event"
      };
    }
  };
  </script>
  
  <style scoped>
  </style>
  