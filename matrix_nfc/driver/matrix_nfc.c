// SPDX-License-Identifier: GPL-2.0-or-later
// Narrow interface to the optional MATRIX Creator NFC slave on spi0.0.
// Each 16-bit transfer uses the core driver's existing per-transfer mutex.
#include <linux/fs.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/spi/spi.h>
#include "matrixio-core.h"

#define BASE 0x6f00
#define STATUS _IO('N', 2)
#define RESPONSE _IO('N', 3)
#define POWER _IO('N', 4)
#define COMMAND _IO('N', 5)
#define OFF 0xde00
#define ON 0xac01
#define IDENTIFY _IO('N', 6)

static atomic_t taken = ATOMIC_INIT(0);

static int signature(struct matrixio *bus)
{
	__le16 a, b;
	int e = matrixio_read(bus, BASE, 2, &a);

	if (!e)
		e = matrixio_read(bus, BASE + 1, 2, &b);
	if (e)
		return e;
	return le16_to_cpu(a) == 0x4e46 && le16_to_cpu(b) == 0x4301 ? 0 : -ENODEV;
}

static long transfer(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct device *dev = file->private_data;
	struct matrixio *bus;
	__le16 word;
	int ret = -ENODEV;

	/* Serialize against removal. No bus pointer survives device_unlock. */
	device_lock(dev);
	if (!dev->driver || strcmp(dev->driver->name, "matrixio-core"))
		goto out;
	bus = dev_get_drvdata(dev);
	if (!bus)
		goto out;
	switch (cmd) {
	case IDENTIFY:
		ret = signature(bus);
		break;
	case STATUS:
	case RESPONSE:
		ret = matrixio_read(bus, BASE + (cmd == STATUS ? 2 : 3), 2, &word);
		if (!ret)
			ret = le16_to_cpu(word);
		break;
	case POWER:
	case COMMAND:
		ret = -EINVAL;
		if (cmd == POWER && arg != OFF && arg != ON)
			break;
		if (cmd == COMMAND && (arg > 0xffff || (arg & 0x0100)))
			break;
		if (cmd == POWER && (ret = signature(bus)) != 0)
			break;
		word = cpu_to_le16(arg);
		ret = matrixio_write(bus, BASE + (cmd == POWER ? 2 : 3), 2, &word);
		break;
	default:
		ret = -ENOTTY;
	}
out:
	device_unlock(dev);
	return ret;
}

static int nfc_open(struct inode *inode, struct file *file)
{
	struct device *dev;
	int ret = -ENODEV;

	if (atomic_cmpxchg(&taken, 0, 1))
		return -EBUSY;
	dev = bus_find_device_by_name(&spi_bus_type, NULL, "spi0.0");
	if (dev) {
		file->private_data = dev;
		ret = transfer(file, IDENTIFY, 0);
		if (!ret)
			return 0;
		put_device(dev);
	}
	atomic_set(&taken, 0);
	return ret;
}

static int nfc_release(struct inode *inode, struct file *file)
{
	transfer(file, POWER, OFF);
	put_device(file->private_data);
	atomic_set(&taken, 0);
	return 0;
}

static const struct file_operations nfc_ops = {
	.owner = THIS_MODULE,
	.open = nfc_open,
	.release = nfc_release,
	.unlocked_ioctl = transfer,
#ifdef CONFIG_COMPAT
	.compat_ioctl = transfer,
#endif
};

static struct miscdevice nfc = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "matrix-nfc",
	.fops = &nfc_ops,
	.mode = 0600,
};
module_misc_device(nfc);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Exclusive MATRIX Creator PN512 register bridge");
