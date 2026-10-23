import { uploadSingleCategoryPhoto } from './batch_upload_categories.mjs';

async function uploadSteel() {
  const path = 'C:\\Users\\user\\.gemini\\antigravity\\brain\\9300fd7d-0ed7-407e-b80a-02bfe6e44d4f\\steel_iron_reinforcement_clean_1792791570463.jpg';
  const res = await uploadSingleCategoryPhoto(path, 'steel-iron-reinforcement');
  console.log('Steel uploaded:', JSON.stringify(res, null, 2));
}

uploadSteel();
