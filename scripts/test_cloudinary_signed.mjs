import crypto from 'node:crypto';

const cloudName = "lw0zczk9";
const apiKey = "615545386117974";
const apiSecret = "yaduwzeaIfjcC3tKfrmjoqiqmBg";

// Delivery transformation for thumb/card:
// In Cloudinary, authenticated delivery URL format:
// https://res.cloudinary.com/<cloud>/image/authenticated/s--<signature>--/<transforms>/<public_id>

function signDelivery(publicId, transform, deliveryType = 'authenticated') {
  const toSign = `${transform ? transform + '/' : ''}${publicId}${apiSecret}`;
  const sig = crypto.createHash('sha1').update(toSign).digest('base64')
    .replace(/\+/g, '-').replace(/\//g, '_').substring(0, 8);
  return `https://res.cloudinary.com/${cloudName}/image/${deliveryType}/s--${sig}--/${transform ? transform + '/' : ''}${publicId}`;
}

async function testSignedUrl() {
  const publicId = "openmarkets/09c51cb2-356e-4d55-abac-ec065de14282/00453ae1-b1f9-4b24-afda-c110df263f19"; // stainless steel
  const transform = "c_fill,g_auto,w_600,h_600,q_auto,f_auto";
  const url = signDelivery(publicId, transform, 'authenticated');
  console.log('Signed URL:', url);

  const res = await fetch(url);
  console.log('Status:', res.status);
  console.log('Headers:', res.headers.get('content-type'), res.headers.get('content-length'));
}

testSignedUrl();
